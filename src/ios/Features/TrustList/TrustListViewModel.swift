import Combine
import Foundation

private func isMeaningfulPeerAlias(_ alias: String, peerId: String) -> Bool {
	let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
	return !trimmed.isEmpty && trimmed.caseInsensitiveCompare(peerId) != .orderedSame
}

private func resolvedDirectoryPeerAlias(
	entry: PeerDirectoryEntry,
	existingPeer: PeerBridgeModel?
) -> String {
	if isMeaningfulPeerAlias(entry.displayAlias, peerId: entry.userNameId) {
		return entry.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	if let existingPeer, isMeaningfulPeerAlias(existingPeer.displayAlias, peerId: entry.userNameId) {
		return existingPeer.displayAlias
	}
	let trimmedDirectoryAlias = entry.displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmedDirectoryAlias.isEmpty ? entry.userNameId : trimmedDirectoryAlias
}

private func resolvedUpdatedContactRecord(
	from entry: PeerDirectoryEntry,
	existingPeer: PeerBridgeModel
) -> TrustedContactRecord? {
	let nextAlias = resolvedDirectoryPeerAlias(entry: entry, existingPeer: existingPeer)
	let nextEmoji = resolvedPeerAvatarEmoji(entry.avatarEmoji)
	let nextDeviceName = entry.deviceName.isEmpty ? existingPeer.deviceName : entry.deviceName
	let nextFingerprint =
		entry.fingerprintHex.isEmpty ? existingPeer.fingerprintHex : entry.fingerprintHex
	let hasChanged =
		nextAlias != existingPeer.displayAlias
		|| nextEmoji != existingPeer.avatarEmoji
		|| nextDeviceName != existingPeer.deviceName
		|| nextFingerprint.caseInsensitiveCompare(existingPeer.fingerprintHex) != .orderedSame
	guard hasChanged else { return nil }

	return TrustedContactRecord(
		peerIdentifier: existingPeer.id,
		displayAlias: nextAlias,
		deviceName: nextDeviceName,
		avatarEmoji: nextEmoji,
		fingerprintHex: nextFingerprint,
		isTrusted: existingPeer.isTrusted,
		linkedUid: entry.ownerUid
	)
}

private func peersExcludingLocalDevice(
	_ peers: [PeerBridgeModel],
	localUserNameId: String
) -> [PeerBridgeModel] {
	let trimmedLocalId = localUserNameId.trimmingCharacters(in: .whitespacesAndNewlines)
	guard !trimmedLocalId.isEmpty else { return peers }
	return peers.filter {
		$0.id.caseInsensitiveCompare(trimmedLocalId) != .orderedSame
	}
}

private func trustedContactRecord(for peer: PeerBridgeModel) -> TrustedContactRecord {
	let trimmedFingerprint = peer.fingerprintHex.trimmingCharacters(in: .whitespacesAndNewlines)
	let resolvedFingerprint =
		trimmedFingerprint.isEmpty ? String(repeating: "0", count: 64) : trimmedFingerprint
	return TrustedContactRecord(
		peerIdentifier: peer.id,
		displayAlias: peer.displayAlias,
		deviceName: peer.deviceName,
		avatarEmoji: peer.avatarEmoji,
		fingerprintHex: resolvedFingerprint,
		isTrusted: true
	)
}

private func peersMatchingFilter(
	_ peers: [PeerBridgeModel],
	filter: TrustListFilter,
	nearbyPeerIds: Set<String>
) -> [PeerBridgeModel] {
	switch filter {
	case .all:
		return peers
	case .trusted:
		return peers.filter(\.isTrusted)
	case .nearby:
		return peers.filter { nearbyPeerIds.contains($0.id) }
	}
}

private func peersMatchingSearch(
	_ peers: [PeerBridgeModel],
	query: String
) -> [PeerBridgeModel] {
	let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
	guard !trimmedQuery.isEmpty else { return peers }

	return peers.filter { peer in
		peer.displayAlias.localizedCaseInsensitiveContains(trimmedQuery)
			|| peer.deviceName.localizedCaseInsensitiveContains(trimmedQuery)
			|| peer.id.localizedCaseInsensitiveContains(trimmedQuery)
	}
}

@MainActor
public final class TrustListViewModel: ObservableObject {
	@Published public private(set) var peers: [PeerBridgeModel] = []
	@Published public private(set) var nearbyPeerIds: Set<String> = []
	@Published public private(set) var localUserNameId: String
	@Published public private(set) var didCopySocialId: Bool = false
	@Published public private(set) var isAuthenticated: Bool
	@Published public var selectedFilter: TrustListFilter = .all
	@Published public var searchQuery: String = ""
	@Published public var isAddDrawerExpanded: Bool = false
	@Published public var newUserIdInput: String = ""
	@Published public var pendingConfirmation: TrustListConfirmationAction?
	@Published public var errorMessage: String?

	private let identityPort: any LocalIdentityPort
	private let peerDirectoryPort: any PeerDirectoryPort
	private let networkTransportPort: any NetworkTransportPort
	private let authSessionProvider: any AuthSessionProviding
	private let clipboardWriter: any ClipboardWriting
	private let peerDirectoryLookup: (any PeerDirectoryLookingUp)?
	private let ownAccountDeviceProvider: (any OwnAccountDeviceProviding)?
	private let trustedContactsCoordinator: (any TrustedContactsCoordinating)?
	private var ownDeviceIds: Set<String>
	private var directoryRefreshedPeerIds: Set<String> = []
	private var copyFeedbackResetTask: Task<Void, Never>?
	private var isShowingAuthenticationRequiredError: Bool = false

	public init(
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: any PeerDirectoryPort,
		networkTransportPort: any NetworkTransportPort,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		clipboardWriter: any ClipboardWriting = SystemClipboardWriter(),
		peerDirectoryLookup: (any PeerDirectoryLookingUp)? = nil,
		ownAccountDeviceProvider: (any OwnAccountDeviceProviding)? = nil,
		trustedContactsCoordinator: (any TrustedContactsCoordinating)? = nil
	) {
		self.identityPort = identityPort
		self.peerDirectoryPort = peerDirectoryPort
		self.networkTransportPort = networkTransportPort
		self.authSessionProvider = authSessionProvider
		self.clipboardWriter = clipboardWriter
		self.peerDirectoryLookup = peerDirectoryLookup
		self.ownAccountDeviceProvider = ownAccountDeviceProvider
		self.trustedContactsCoordinator = trustedContactsCoordinator
		self.ownDeviceIds = ownAccountDeviceProvider?.currentOwnDeviceIds() ?? []
		self.localUserNameId = identityPort.currentIdentity().userNameId
		self.isAuthenticated = authSessionProvider.currentSession().isAuthenticated
	}

	public var filteredPeers: [PeerBridgeModel] {
		let remotePeers = peersExcludingLocalDevice(peers, localUserNameId: localUserNameId)
		let categoryPeers = peersMatchingFilter(
			remotePeers,
			filter: selectedFilter,
			nearbyPeerIds: nearbyPeerIds
		)
		return peersMatchingSearch(categoryPeers, query: searchQuery)
	}

	public func isNearbyPeer(_ peer: PeerBridgeModel) -> Bool {
		nearbyPeerIds.contains(peer.id)
	}

	public func startObservingAuthSession() async {
		for await session in authSessionProvider.observeSession() {
			await applySessionState(session)
		}
	}

	public func startObservingDiscoveredPeers() async {
		for await _ in peerDirectoryPort.peersStream {
			guard isAuthenticated else { continue }
			await loadPeers()
		}
	}

	public func startObservingOwnAccountDevices() async {
		guard let ownAccountDeviceProvider else { return }
		for await updatedIds in ownAccountDeviceProvider.observeOwnDeviceIds() {
			ownDeviceIds = updatedIds
			peers = annotatingOwnAccountDevices(peers, ownDeviceIds: updatedIds)
		}
	}

	public func loadPeers() async {
		refreshIdentity()
		guard isAuthenticated else {
			peers = []
			nearbyPeerIds = []
			return
		}

		do {
			try await reloadLocalPeersSnapshot()
			await refreshPendingSavedPeersFromDirectory()
		} catch {
			updateErrorMessage(error.localizedDescription)
		}
	}

	public func refreshPeers() async {
		guard isAuthenticated else { return }
		directoryRefreshedPeerIds.removeAll()
		try? await networkTransportPort.refreshDiscovery()
		await loadPeers()
	}

	public func refreshIdentity() {
		localUserNameId = identityPort.currentIdentity().userNameId
	}

	public func copySocialId() {
		guard requireAuthenticatedSession() else { return }
		refreshIdentity()
		clipboardWriter.writePlainText(localUserNameId)
		didCopySocialId = true
		scheduleCopyFeedbackReset()
	}

	public func toggleAddDrawer() {
		guard requireAuthenticatedSession() else { return }
		isAddDrawerExpanded.toggle()
	}

	public func dismissError() {
		updateErrorMessage(nil)
	}

	public func requestAddUserConfirmation() {
		guard requireAuthenticatedSession() else { return }
		let trimmedId = newUserIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty, !rejectIfLocalDevice(trimmedId) else { return }

		pendingConfirmation = .addUser(identifier: trimmedId)
	}

	public func requestToggleTrustConfirmation(for peer: PeerBridgeModel) {
		guard requireAuthenticatedSession() else { return }
		pendingConfirmation = .toggleTrust(peer)
	}

	public func cancelPendingConfirmation() {
		pendingConfirmation = nil
	}

	public func confirmPendingAction() async {
		guard let action = pendingConfirmation else { return }
		await confirmAction(action)
	}

	public func confirmAction(_ action: TrustListConfirmationAction) async {
		guard requireAuthenticatedSession() else { return }
		pendingConfirmation = nil
		switch action {
		case .addUser:
			await submitNewUser()
		case .toggleTrust(let peer):
			await toggleTrust(for: peer)
		}
	}

	public func toggleTrust(for peer: PeerBridgeModel) async {
		guard requireAuthenticatedSession() else { return }
		do {
			try await applyLocalTrustToggle(for: peer)
			try await syncTrustToggleToCloud(for: peer)
		} catch {
			updateErrorMessage(error.localizedDescription)
		}

		await loadPeers()
	}

	public func submitNewUser() async {
		guard requireAuthenticatedSession() else { return }
		let trimmedId = newUserIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty, !rejectIfLocalDevice(trimmedId) else { return }

		do {
			let contactRecord = try await addTrustedPeer(identifier: trimmedId)
			clearAddDrawerInputs()
			try await trustedContactsCoordinator?.syncUpsertContact(contactRecord)
		} catch {
			updateErrorMessage(error.localizedDescription)
		}
		await loadPeers()
	}

	private func applyLocalTrustToggle(for peer: PeerBridgeModel) async throws {
		if peer.isTrusted {
			_ = try await peerDirectoryPort.removePeer(id: peer.id)
		} else {
			try await peerDirectoryPort.setPeerTrust(id: peer.id, isTrusted: true)
		}
	}

	private func syncTrustToggleToCloud(for peer: PeerBridgeModel) async throws {
		guard let trustedContactsCoordinator else { return }
		if peer.isTrusted {
			try await trustedContactsCoordinator.syncDeleteContact(peerIdentifier: peer.id)
		} else {
			try await trustedContactsCoordinator.syncUpsertContact(trustedContactRecord(for: peer))
		}
	}

	private func rejectIfLocalDevice(_ identifier: String) -> Bool {
		let localId = identityPort.currentIdentity().userNameId
			.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !localId.isEmpty,
			identifier.caseInsensitiveCompare(localId) == .orderedSame
		else {
			return false
		}

		updateErrorMessage(
			AirShipLocalization.string("You cannot add your own device to the trust list.")
		)
		return true
	}

	private func addTrustedPeer(identifier: String) async throws -> TrustedContactRecord {
		let existingPeer = peers.first(where: {
			$0.id.caseInsensitiveCompare(identifier) == .orderedSame
		})

		if let directoryEntry = try await lookupDirectoryPeerIfAvailable(
			identifier: identifier,
			existingPeer: existingPeer
		) {
			return try await addDirectoryPeer(entry: directoryEntry, existingPeer: existingPeer)
		}

		if let existingPeer {
			return try await addExistingPeer(identifier: existingPeer.id, existingPeer: existingPeer)
		}

		return try await addPlaceholderPeer(identifier: identifier)
	}

	private func lookupDirectoryPeerIfAvailable(
		identifier: String,
		existingPeer: PeerBridgeModel?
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
		existingPeer: PeerBridgeModel?
	) async throws -> TrustedContactRecord {
		let resolvedAlias = resolvedDirectoryPeerAlias(entry: entry, existingPeer: existingPeer)
		let resolvedDeviceName =
			entry.deviceName.isEmpty ? (existingPeer?.deviceName ?? "") : entry.deviceName
		let resolvedEmoji = resolvedPeerAvatarEmoji(entry.avatarEmoji)
		directoryRefreshedPeerIds.insert(entry.userNameId)
		try await peerDirectoryPort.addPeer(
			Peer(
				id: entry.userNameId,
				displayAlias: resolvedAlias,
				fingerprintHex: entry.fingerprintHex,
				isTrusted: true,
				avatarEmoji: resolvedEmoji,
				deviceName: resolvedDeviceName
			)
		)

		return TrustedContactRecord(
			peerIdentifier: entry.userNameId,
			displayAlias: resolvedAlias,
			deviceName: resolvedDeviceName,
			avatarEmoji: resolvedEmoji,
			fingerprintHex: entry.fingerprintHex,
			isTrusted: true,
			linkedUid: entry.ownerUid
		)
	}

	private func addPlaceholderPeer(identifier: String) async throws -> TrustedContactRecord {
		let placeholderFingerprint = String(repeating: "0", count: 64)
		try await peerDirectoryPort.addPeer(
			Peer(
				id: identifier,
				displayAlias: identifier,
				fingerprintHex: placeholderFingerprint,
				isTrusted: true
			)
		)

		return TrustedContactRecord(
			peerIdentifier: identifier,
			displayAlias: identifier,
			fingerprintHex: placeholderFingerprint,
			isTrusted: true
		)
	}

	private func reloadLocalPeersSnapshot() async throws {
		let fetchedPeers = try await peerDirectoryPort.listPeers()
		peers = annotatingOwnAccountDevices(fetchedPeers, ownDeviceIds: ownDeviceIds)
		let discoveredPeers = try await peerDirectoryPort.listDiscoveredPeers()
		nearbyPeerIds = Set(discoveredPeers.map(\.id))
	}

	private func refreshPendingSavedPeersFromDirectory() async {
		guard let peerDirectoryLookup else { return }
		let pendingPeers = peers.filter {
			($0.isSaved || $0.isTrusted)
				&& !nearbyPeerIds.contains($0.id)
				&& !directoryRefreshedPeerIds.contains($0.id)
		}
		guard !pendingPeers.isEmpty else { return }
		pendingPeers.forEach { directoryRefreshedPeerIds.insert($0.id) }

		var didUpdateAny = false
		for peer in pendingPeers {
			if await refreshSavedPeer(peer, using: peerDirectoryLookup) {
				didUpdateAny = true
			}
		}

		if didUpdateAny && isAuthenticated {
			try? await reloadLocalPeersSnapshot()
		}
	}

	private func refreshSavedPeer(
		_ peer: PeerBridgeModel,
		using lookup: any PeerDirectoryLookingUp
	) async -> Bool {
		guard let entry = try? await lookup.lookupPeer(userNameId: peer.id),
			let updatedRecord = resolvedUpdatedContactRecord(from: entry, existingPeer: peer)
		else {
			return false
		}

		try? await peerDirectoryPort.addPeer(
			Peer(
				id: peer.id,
				displayAlias: updatedRecord.displayAlias,
				fingerprintHex: updatedRecord.fingerprintHex,
				isTrusted: peer.isTrusted,
				avatarEmoji: updatedRecord.avatarEmoji,
				deviceName: updatedRecord.deviceName
			)
		)
		if peer.isTrusted {
			try? await trustedContactsCoordinator?.syncUpsertContact(updatedRecord)
		}
		return true
	}

	private func addExistingPeer(
		identifier: String,
		existingPeer: PeerBridgeModel
	) async throws -> TrustedContactRecord {
		try await peerDirectoryPort.addPeer(
			Peer(
				id: identifier,
				displayAlias: existingPeer.displayAlias,
				fingerprintHex: existingPeer.fingerprintHex,
				isTrusted: true,
				avatarEmoji: existingPeer.avatarEmoji,
				deviceName: existingPeer.deviceName
			)
		)

		return TrustedContactRecord(
			peerIdentifier: identifier,
			displayAlias: existingPeer.displayAlias,
			deviceName: existingPeer.deviceName,
			avatarEmoji: existingPeer.avatarEmoji,
			fingerprintHex: existingPeer.fingerprintHex,
			isTrusted: true
		)
	}

	private func clearAddDrawerInputs() {
		newUserIdInput = ""
		isAddDrawerExpanded = false
	}

	private func updateErrorMessage(_ message: String?, isAuthenticationRequired: Bool = false) {
		errorMessage = message
		isShowingAuthenticationRequiredError = message != nil && isAuthenticationRequired
	}

	private func requireAuthenticatedSession() -> Bool {
		guard !isAuthenticated else { return true }
		updateErrorMessage(
			AuthError.authenticationRequired.errorDescription, isAuthenticationRequired: true)
		return false
	}

	private func applySessionState(_ session: AuthSessionState) async {
		isAuthenticated = session.isAuthenticated
		guard isAuthenticated else {
			resetSignedOutState()
			return
		}

		if isShowingAuthenticationRequiredError {
			updateErrorMessage(nil)
		}

		await loadPeers()
	}

	private func scheduleCopyFeedbackReset() {
		copyFeedbackResetTask?.cancel()
		copyFeedbackResetTask = Task { [weak self] in
			try? await Task.sleep(for: .seconds(2))
			guard !Task.isCancelled else { return }
			self?.didCopySocialId = false
		}
	}

	private func resetSignedOutState() {
		copyFeedbackResetTask?.cancel()
		copyFeedbackResetTask = nil
		didCopySocialId = false
		pendingConfirmation = nil
		peers = []
		nearbyPeerIds = []
		directoryRefreshedPeerIds.removeAll()
		selectedFilter = .all
		searchQuery = ""
		clearAddDrawerInputs()
	}
}
