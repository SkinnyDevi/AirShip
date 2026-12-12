import AirShipDomain
import Foundation
import Network

private let placeholderFingerprintHex = String(repeating: "0", count: 64)

private struct StoredPeerMetadataUpdate {
	let alias: String
	let fingerprintHex: String
	let avatarEmoji: String
	let deviceName: String
}

internal actor PeerDirectorySynchronizer {
	private let rustCore: any RustCoreControlling
	private let browser: any PeerBrowserProtocol
	private let ffiQueue: DispatchQueue

	private var activeGeneration: UInt64 = 0
	private var discoveredPeers: [PeerBridgeModel] = []
	private var storedPeers: [PeerBridgeModel]
	private var peerContinuations: [UUID: AsyncStream<[PeerBridgeModel]>.Continuation] = [:]

	init(
		rustCore: any RustCoreControlling,
		browser: any PeerBrowserProtocol,
		ffiQueue: DispatchQueue
	) {
		self.rustCore = rustCore
		self.browser = browser
		self.ffiQueue = ffiQueue
		self.storedPeers = (try? rustCore.listAllPeers()) ?? []
	}

	func startBrowsing(
		localUserNameId: String,
		generation: UInt64,
		onFailure: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async {
		activeGeneration = generation
		await browser.startBrowsing(
			localUserNameId: localUserNameId,
			onPeersChanged: { [weak self] records in
				Task { await self?.handleDiscoveredRecords(records, generation: generation) }
			},
			onFailure: onFailure
		)
	}

	func stopBrowsing(clearDiscovered: Bool) async {
		activeGeneration += 1
		await browser.stopBrowsing()
		guard clearDiscovered else { return }
		discoveredPeers = []
		broadcastCurrentPeers()
	}

	func clearDiscoveredPeers() {
		discoveredPeers = []
		broadcastCurrentPeers()
	}

	func endpoint(forPeerId peerId: String) async -> NWEndpoint? {
		await browser.endpoint(forPeerId: peerId)
	}

	func currentPeerSnapshot() throws -> [PeerBridgeModel] {
		storedPeers = try rustCore.listAllPeers()
		return mergePeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
	}

	func currentDiscoveredPeerSnapshot() throws -> [PeerBridgeModel] {
		storedPeers = try rustCore.listAllPeers()
		return mergeDiscoveredPeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
	}

	func registerPeerObserver(
		id: UUID,
		continuation: AsyncStream<[PeerBridgeModel]>.Continuation
	) {
		peerContinuations[id] = continuation
		continuation.yield(
			mergeDiscoveredPeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
		)
	}

	func removePeerObserver(id: UUID) {
		peerContinuations.removeValue(forKey: id)
	}

	func setPeerTrust(peerIdentifier: String, isTrusted: Bool) throws {
		do {
			try rustCore.setPeerTrustStatus(peerIdentifier: peerIdentifier, isTrusted: isTrusted)
		} catch CoreBridgeError.peerNotFound {
			try persistDiscoveredPeerWithTrust(peerIdentifier: peerIdentifier, isTrusted: isTrusted)
		}
		try reloadAndBroadcastStoredPeers()
	}

	func revokeCloudTrustSession() async throws {
		let core = rustCore
		let updatedPeers = try await runBlockingFfi(on: ffiQueue) {
			let currentPeers = try core.listAllPeers()
			for peer in currentPeers where peer.isTrusted {
				try core.setPeerTrustStatus(peerIdentifier: peer.id, isTrusted: false)
			}
			return try core.listAllPeers()
		}
		storedPeers = updatedPeers
		broadcastCurrentPeers()
	}

	func addPeer(_ peer: PeerBridgeModel) throws {
		try rustCore.addPeer(
			identifier: peer.id,
			alias: peer.displayAlias,
			fingerprintHex: peer.fingerprintHex,
			isTrusted: peer.isTrusted,
			avatarEmoji: peer.avatarEmoji,
			deviceName: peer.deviceName
		)
		try reloadAndBroadcastStoredPeers()
	}

	func removePeer(identifier: String) throws -> Bool {
		let removed = try rustCore.removePeer(identifier: identifier)
		try reloadAndBroadcastStoredPeers()
		return removed
	}

	private func persistDiscoveredPeerWithTrust(
		peerIdentifier: String,
		isTrusted: Bool
	) throws {
		guard let discovered = discoveredPeers.first(where: { $0.id == peerIdentifier }) else {
			throw CoreBridgeError.peerNotFound(peerIdentifier)
		}
		try rustCore.addPeer(
			identifier: discovered.id,
			alias: discovered.displayAlias,
			fingerprintHex: discovered.fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: discovered.avatarEmoji,
			deviceName: discovered.deviceName
		)
	}

	private func reloadAndBroadcastStoredPeers() throws {
		storedPeers = try rustCore.listAllPeers()
		broadcastCurrentPeers()
	}

	private func handleDiscoveredRecords(
		_ records: [DiscoveredPeerRecord],
		generation: UInt64
	) {
		guard generation == activeGeneration else { return }
		discoveredPeers = records.map(\.peerModel)
		refreshStoredAliasesFromDiscovery()
		broadcastCurrentPeers()
	}

	private func refreshStoredAliasesFromDiscovery() {
		let discoveredById = Dictionary(
			discoveredPeers.map { ($0.id, $0) },
			uniquingKeysWith: { first, _ in first }
		)
		var didUpdateStoredPeers = false
		for storedPeer in storedPeers {
			if applyDiscoveredAliasUpdate(to: storedPeer, discoveredById: discoveredById) {
				didUpdateStoredPeers = true
			}
		}
		if didUpdateStoredPeers {
			storedPeers = (try? rustCore.listAllPeers()) ?? storedPeers
		}
	}

	private func applyDiscoveredAliasUpdate(
		to storedPeer: PeerBridgeModel,
		discoveredById: [String: PeerBridgeModel]
	) -> Bool {
		guard let discovered = discoveredById[storedPeer.id],
			let update = resolvedPeerMetadataUpdate(storedPeer: storedPeer, discoveredPeer: discovered)
		else {
			return false
		}
		do {
			try rustCore.addPeer(
				identifier: storedPeer.id,
				alias: update.alias,
				fingerprintHex: update.fingerprintHex,
				isTrusted: storedPeer.isTrusted,
				avatarEmoji: update.avatarEmoji,
				deviceName: update.deviceName
			)
			return true
		} catch {
			return false
		}
	}

	private func broadcastCurrentPeers() {
		let snapshot = mergeDiscoveredPeers(discoveredPeers: discoveredPeers, storedPeers: storedPeers)
		for continuation in peerContinuations.values {
			continuation.yield(snapshot)
		}
	}
	private func sortedPeersByAlias(_ peers: some Sequence<PeerBridgeModel>) -> [PeerBridgeModel] {
		peers.sorted { leftPeer, rightPeer in
			leftPeer.displayAlias.localizedCaseInsensitiveCompare(rightPeer.displayAlias)
				== .orderedAscending
		}
	}

	private func resolvedDiscoveredPeersById(
		discoveredPeers: [PeerBridgeModel],
		storedPeers: [PeerBridgeModel]
	) -> [String: PeerBridgeModel] {
		let storedById = Dictionary(
			storedPeers.map { ($0.id, $0) },
			uniquingKeysWith: { _, latest in latest }
		)

		var peersById: [String: PeerBridgeModel] = [:]
		for peer in discoveredPeers {
			let stored = storedById[peer.id]
			let resolvedDeviceName =
				peer.deviceName.isEmpty ? (stored?.deviceName ?? "") : peer.deviceName
			peersById[peer.id] = PeerBridgeModel(
				id: peer.id,
				displayAlias: peer.displayAlias,
				fingerprintHex: peer.fingerprintHex,
				isTrusted: stored?.isTrusted ?? peer.isTrusted,
				avatarEmoji: peer.avatarEmoji,
				deviceName: resolvedDeviceName,
				isOwnAccountDevice: peer.isOwnAccountDevice || (stored?.isOwnAccountDevice ?? false),
				isSaved: stored != nil
			)
		}
		return peersById
	}

	private func mergeDiscoveredPeers(
		discoveredPeers: [PeerBridgeModel],
		storedPeers: [PeerBridgeModel]
	) -> [PeerBridgeModel] {
		let peersById = resolvedDiscoveredPeersById(
			discoveredPeers: discoveredPeers,
			storedPeers: storedPeers
		)
		return sortedPeersByAlias(peersById.values)
	}

	private func mergePeers(
		discoveredPeers: [PeerBridgeModel],
		storedPeers: [PeerBridgeModel]
	) -> [PeerBridgeModel] {
		var peersById = resolvedDiscoveredPeersById(
			discoveredPeers: discoveredPeers,
			storedPeers: storedPeers
		)
		for storedPeer in storedPeers where peersById[storedPeer.id] == nil {
			peersById[storedPeer.id] = PeerBridgeModel(
				id: storedPeer.id,
				displayAlias: storedPeer.displayAlias,
				fingerprintHex: storedPeer.fingerprintHex,
				isTrusted: storedPeer.isTrusted,
				avatarEmoji: storedPeer.avatarEmoji,
				deviceName: storedPeer.deviceName,
				isOwnAccountDevice: storedPeer.isOwnAccountDevice,
				isSaved: true
			)
		}
		return sortedPeersByAlias(peersById.values)
	}

	private func refreshedStoredPeerFingerprint(
		storedFingerprint: String,
		discoveredFingerprint: String
	) -> String? {
		let trimmedStored = storedFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
		let trimmedDiscovered = discoveredFingerprint.trimmingCharacters(in: .whitespacesAndNewlines)
		if trimmedStored.caseInsensitiveCompare(trimmedDiscovered) == .orderedSame {
			return trimmedStored
		}

		let isPlaceholder = trimmedStored == placeholderFingerprintHex || trimmedStored.isEmpty
		guard isPlaceholder, trimmedDiscovered.count == 64 else {
			return nil
		}
		return trimmedDiscovered
	}

	private func resolvedPeerMetadataUpdate(
		storedPeer: PeerBridgeModel,
		discoveredPeer: PeerBridgeModel
	) -> StoredPeerMetadataUpdate? {
		let trimmedAlias = discoveredPeer.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
		let isMeaningfulAlias =
			!trimmedAlias.isEmpty
			&& trimmedAlias.caseInsensitiveCompare(discoveredPeer.id) != .orderedSame
		let nextAlias = isMeaningfulAlias ? trimmedAlias : storedPeer.displayAlias
		let nextEmoji = resolvedPeerAvatarEmoji(discoveredPeer.avatarEmoji)
		let nextDeviceName =
			discoveredPeer.deviceName.isEmpty ? storedPeer.deviceName : discoveredPeer.deviceName
		let hasChanged =
			nextAlias != storedPeer.displayAlias
			|| nextEmoji != storedPeer.avatarEmoji
			|| nextDeviceName != storedPeer.deviceName
		guard hasChanged else { return nil }

		guard
			let resolvedFingerprint = refreshedStoredPeerFingerprint(
				storedFingerprint: storedPeer.fingerprintHex,
				discoveredFingerprint: discoveredPeer.fingerprintHex
			)
		else {
			return nil
		}

		return StoredPeerMetadataUpdate(
			alias: nextAlias,
			fingerprintHex: resolvedFingerprint,
			avatarEmoji: nextEmoji,
			deviceName: nextDeviceName
		)
	}
}
