import Foundation

private let placeholderPeerFingerprintHex = String(repeating: "0", count: 64)

private func isMeaningfulDirectoryAlias(_ alias: String, peerId: String) -> Bool {
	let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
	return !trimmed.isEmpty && trimmed.caseInsensitiveCompare(peerId) != .orderedSame
}

private func resolvedPeerAlias(
	entry: PeerDirectoryEntry,
	existingPeer: Peer?
) -> String {
	if isMeaningfulDirectoryAlias(entry.displayAlias, peerId: entry.userNameId) {
		return entry.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	if let existingPeer,
		isMeaningfulDirectoryAlias(existingPeer.displayAlias, peerId: entry.userNameId)
	{
		return existingPeer.displayAlias
	}

	let trimmedEntryAlias = entry.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmedEntryAlias.isEmpty ? entry.userNameId : trimmedEntryAlias
}

public struct ResolvedPeerAdditionResult: Equatable, Sendable {
	public let contactRecord: TrustedContactRecord
	public let wasDirectoryResolved: Bool

	public init(contactRecord: TrustedContactRecord, wasDirectoryResolved: Bool) {
		self.contactRecord = contactRecord
		self.wasDirectoryResolved = wasDirectoryResolved
	}
}

public struct ResolveAndAddPeerUseCase: Sendable {
	private let identityPort: any LocalIdentityPort
	private let peerDirectoryPort: any PeerDirectoryPort
	private let peerDirectoryLookup: (any PeerDirectoryLookingUp)?
	private let trustedContactsCoordinator: (any TrustedContactsCoordinating)?

	public init(
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: any PeerDirectoryPort,
		peerDirectoryLookup: (any PeerDirectoryLookingUp)? = nil,
		trustedContactsCoordinator: (any TrustedContactsCoordinating)? = nil
	) {
		self.identityPort = identityPort
		self.peerDirectoryPort = peerDirectoryPort
		self.peerDirectoryLookup = peerDirectoryLookup
		self.trustedContactsCoordinator = trustedContactsCoordinator
	}

	public func execute(
		identifier rawIdentifier: String,
		existingPeers: [Peer]
	) async throws -> ResolvedPeerAdditionResult {
		let trimmedId = try validateIdentifier(rawIdentifier)
		let existingPeer = existingPeers.first {
			$0.id.caseInsensitiveCompare(trimmedId) == .orderedSame
		}

		let result = try await persistResolvedPeer(identifier: trimmedId, existingPeer: existingPeer)
		try await trustedContactsCoordinator?.syncUpsertContact(result.contactRecord)
		return result
	}

	private func validateIdentifier(_ rawIdentifier: String) throws -> String {
		let trimmedId = rawIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else {
			throw AirShipDomainError.invalidInput("Peer identifier cannot be empty.")
		}

		let localId = identityPort.currentIdentity().userNameId
			.trimmingCharacters(in: .whitespacesAndNewlines)
		if !localId.isEmpty, trimmedId.caseInsensitiveCompare(localId) == .orderedSame {
			throw AirShipDomainError.invalidInput(
				AirShipLocalization.string("You cannot add your own device to the trust list.")
			)
		}

		return trimmedId
	}

	private func persistResolvedPeer(
		identifier: String,
		existingPeer: Peer?
	) async throws -> ResolvedPeerAdditionResult {
		if let entry = try await lookupDirectoryPeerIfAvailable(
			identifier: identifier,
			existingPeer: existingPeer
		) {
			let record = try await addDirectoryPeer(entry: entry, existingPeer: existingPeer)
			return ResolvedPeerAdditionResult(contactRecord: record, wasDirectoryResolved: true)
		}

		if let existingPeer {
			let record = try await addExistingPeer(existingPeer)
			return ResolvedPeerAdditionResult(contactRecord: record, wasDirectoryResolved: false)
		}

		let record = try await addPlaceholderPeer(identifier: identifier)
		return ResolvedPeerAdditionResult(contactRecord: record, wasDirectoryResolved: false)
	}

	private func lookupDirectoryPeerIfAvailable(
		identifier: String,
		existingPeer: Peer?
	) async throws -> PeerDirectoryEntry? {
		guard let peerDirectoryLookup else { return nil }
		do {
			return try await peerDirectoryLookup.lookupPeer(userNameId: identifier)
		} catch {
			guard existingPeer != nil else { throw error }
			return nil
		}
	}

	private func addDirectoryPeer(
		entry: PeerDirectoryEntry,
		existingPeer: Peer?
	) async throws -> TrustedContactRecord {
		let alias = resolvedPeerAlias(entry: entry, existingPeer: existingPeer)
		let deviceName = entry.deviceName.isEmpty ? (existingPeer?.deviceName ?? "") : entry.deviceName
		let emoji = resolvedPeerAvatarEmoji(entry.avatarEmoji)
		let peer = Peer(
			id: entry.userNameId,
			displayAlias: alias,
			fingerprintHex: entry.fingerprintHex,
			isTrusted: true,
			avatarEmoji: emoji,
			deviceName: deviceName
		)
		try await peerDirectoryPort.addPeer(peer)
		return TrustedContactRecord(
			peerIdentifier: entry.userNameId,
			displayAlias: alias,
			deviceName: deviceName,
			avatarEmoji: emoji,
			fingerprintHex: entry.fingerprintHex,
			isTrusted: true,
			linkedUid: entry.ownerUid
		)
	}

	private func addExistingPeer(_ existingPeer: Peer) async throws -> TrustedContactRecord {
		let peer = Peer(
			id: existingPeer.id,
			displayAlias: existingPeer.displayAlias,
			fingerprintHex: existingPeer.fingerprintHex,
			isTrusted: true,
			avatarEmoji: existingPeer.avatarEmoji,
			deviceName: existingPeer.deviceName
		)
		try await peerDirectoryPort.addPeer(peer)
		return TrustedContactRecord(
			peerIdentifier: existingPeer.id,
			displayAlias: existingPeer.displayAlias,
			deviceName: existingPeer.deviceName,
			avatarEmoji: existingPeer.avatarEmoji,
			fingerprintHex: existingPeer.fingerprintHex,
			isTrusted: true
		)
	}

	private func addPlaceholderPeer(identifier: String) async throws -> TrustedContactRecord {
		let peer = Peer(
			id: identifier,
			displayAlias: identifier,
			fingerprintHex: placeholderPeerFingerprintHex,
			isTrusted: true
		)
		try await peerDirectoryPort.addPeer(peer)
		return TrustedContactRecord(
			peerIdentifier: identifier,
			displayAlias: identifier,
			fingerprintHex: placeholderPeerFingerprintHex,
			isTrusted: true
		)
	}
}
