import Combine
import Foundation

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
	@Published public var newUserAliasInput: String = ""
	@Published public var pendingConfirmation: TrustListConfirmationAction?
	@Published public var errorMessage: String?

	private let coreBridge: AirShipCoreBridgeProtocol
	private let authSessionProvider: any AuthSessionProviding
	private let clipboardWriter: any ClipboardWriting
	private let peerDirectoryLookup: (any PeerDirectoryLookingUp)?
	private let ownAccountDeviceProvider: (any OwnAccountDeviceProviding)?
	private let trustedContactsCoordinator: (any TrustedContactsCoordinating)?
	private var ownDeviceIds: Set<String>
	private var copyFeedbackResetTask: Task<Void, Never>?
	private var isShowingAuthenticationRequiredError: Bool = false

	public init(
		coreBridge: AirShipCoreBridgeProtocol,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		clipboardWriter: any ClipboardWriting = SystemClipboardWriter(),
		peerDirectoryLookup: (any PeerDirectoryLookingUp)? = nil,
		ownAccountDeviceProvider: (any OwnAccountDeviceProviding)? = nil,
		trustedContactsCoordinator: (any TrustedContactsCoordinating)? = nil
	) {
		self.coreBridge = coreBridge
		self.authSessionProvider = authSessionProvider
		self.clipboardWriter = clipboardWriter
		self.peerDirectoryLookup = peerDirectoryLookup
		self.ownAccountDeviceProvider = ownAccountDeviceProvider
		self.trustedContactsCoordinator = trustedContactsCoordinator
		self.ownDeviceIds = ownAccountDeviceProvider?.currentOwnDeviceIds() ?? []
		self.localUserNameId = coreBridge.getLocalUserNameId()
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
		for await _ in coreBridge.observeDiscoveredPeers() {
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
			let fetchedPeers = try await coreBridge.listPeers()
			peers = annotatingOwnAccountDevices(fetchedPeers, ownDeviceIds: ownDeviceIds)
			let discoveredPeers = try await coreBridge.listDiscoveredPeers()
			nearbyPeerIds = Set(discoveredPeers.map(\.id))
		} catch {
			updateErrorMessage(error.localizedDescription)
		}
	}

	public func refreshPeers() async {
		guard isAuthenticated else { return }
		try? await coreBridge.refreshDiscovery()
		await loadPeers()
	}

	public func refreshIdentity() {
		localUserNameId = coreBridge.getLocalUserNameId()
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

		let trimmedAlias = newUserAliasInput.trimmingCharacters(in: .whitespacesAndNewlines)
		let resolvedAlias = trimmedAlias.isEmpty ? trimmedId : trimmedAlias
		pendingConfirmation = .addUser(identifier: trimmedId, alias: resolvedAlias)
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

		let trimmedAlias = newUserAliasInput.trimmingCharacters(in: .whitespacesAndNewlines)
		let resolvedAlias = trimmedAlias.isEmpty ? trimmedId : trimmedAlias

		do {
			let contactRecord = try await addTrustedPeer(identifier: trimmedId, alias: resolvedAlias)
			clearAddDrawerInputs()
			try await trustedContactsCoordinator?.syncUpsertContact(contactRecord)
		} catch {
			updateErrorMessage(error.localizedDescription)
		}
		await loadPeers()
	}

	private func applyLocalTrustToggle(for peer: PeerBridgeModel) async throws {
		if peer.isTrusted {
			_ = try await coreBridge.removePeer(identifier: peer.id)
		} else {
			try await coreBridge.setPeerTrust(peerIdentifier: peer.id, isTrusted: true)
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
		let localId = coreBridge.getLocalUserNameId().trimmingCharacters(in: .whitespacesAndNewlines)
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

	private func addTrustedPeer(identifier: String, alias: String) async throws
		-> TrustedContactRecord
	{
		if let directoryEntry = try? await peerDirectoryLookup?.lookupPeer(userNameId: identifier) {
			return try await addDirectoryPeer(identifier: identifier, alias: alias, entry: directoryEntry)
		}

		if let existingPeer = peers.first(where: { $0.id == identifier }) {
			return try await addExistingPeer(
				identifier: identifier, alias: alias, existingPeer: existingPeer)
		}

		let placeholderFingerprint = String(repeating: "0", count: 64)
		try await coreBridge.addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: placeholderFingerprint,
			isTrusted: true
		)

		return TrustedContactRecord(
			peerIdentifier: identifier,
			displayAlias: alias,
			fingerprintHex: placeholderFingerprint,
			isTrusted: true
		)
	}

	private func addDirectoryPeer(
		identifier: String,
		alias: String,
		entry: PeerDirectoryEntry
	) async throws -> TrustedContactRecord {
		let resolvedAlias = alias == identifier ? entry.displayAlias : alias
		let defaultEmoji = TransferProtocolConstants.defaultAvatarEmoji
		try await coreBridge.addPeer(
			identifier: identifier,
			alias: resolvedAlias,
			fingerprintHex: entry.fingerprintHex,
			isTrusted: true,
			avatarEmoji: defaultEmoji,
			deviceName: entry.deviceName
		)

		return TrustedContactRecord(
			peerIdentifier: identifier,
			displayAlias: resolvedAlias,
			deviceName: entry.deviceName,
			avatarEmoji: defaultEmoji,
			fingerprintHex: entry.fingerprintHex,
			isTrusted: true,
			linkedUid: entry.ownerUid
		)
	}

	private func addExistingPeer(
		identifier: String,
		alias: String,
		existingPeer: PeerBridgeModel
	) async throws -> TrustedContactRecord {
		let resolvedAlias = alias == identifier ? existingPeer.displayAlias : alias
		try await coreBridge.addPeer(
			identifier: identifier,
			alias: resolvedAlias,
			fingerprintHex: existingPeer.fingerprintHex,
			isTrusted: true,
			avatarEmoji: existingPeer.avatarEmoji,
			deviceName: existingPeer.deviceName
		)

		return TrustedContactRecord(
			peerIdentifier: identifier,
			displayAlias: resolvedAlias,
			deviceName: existingPeer.deviceName,
			avatarEmoji: existingPeer.avatarEmoji,
			fingerprintHex: existingPeer.fingerprintHex,
			isTrusted: true
		)
	}

	private func clearAddDrawerInputs() {
		newUserIdInput = ""
		newUserAliasInput = ""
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
		selectedFilter = .all
		searchQuery = ""
		clearAddDrawerInputs()
	}
}
