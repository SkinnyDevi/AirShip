import Combine
import Foundation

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
	private var copyFeedbackResetTask: Task<Void, Never>?

	public init(
		coreBridge: AirShipCoreBridgeProtocol,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		clipboardWriter: any ClipboardWriting = SystemClipboardWriter(),
		peerDirectoryLookup: (any PeerDirectoryLookingUp)? = nil
	) {
		self.coreBridge = coreBridge
		self.authSessionProvider = authSessionProvider
		self.clipboardWriter = clipboardWriter
		self.peerDirectoryLookup = peerDirectoryLookup
		self.localUserNameId = coreBridge.getLocalUserNameId()
		self.isAuthenticated = authSessionProvider.currentSession().isAuthenticated
	}

	public var filteredPeers: [PeerBridgeModel] {
		let categoryPeers = peersMatchingFilter(
			peers,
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

	public func loadPeers() async {
		refreshIdentity()
		guard isAuthenticated else {
			peers = []
			nearbyPeerIds = []
			return
		}

		do {
			peers = try await coreBridge.listPeers()
			let discoveredPeers = try await coreBridge.listDiscoveredPeers()
			nearbyPeerIds = Set(discoveredPeers.map(\.id))
		} catch {
			errorMessage = error.localizedDescription
		}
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
		errorMessage = nil
	}

	public func requestAddUserConfirmation() {
		guard requireAuthenticatedSession() else { return }
		let trimmedId = newUserIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }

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
			if peer.isTrusted {
				_ = try await coreBridge.removePeer(identifier: peer.id)
			} else {
				try await coreBridge.setPeerTrust(peerIdentifier: peer.id, isTrusted: true)
			}

			await loadPeers()
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func submitNewUser() async {
		guard requireAuthenticatedSession() else { return }
		let trimmedId = newUserIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }

		let trimmedAlias = newUserAliasInput.trimmingCharacters(in: .whitespacesAndNewlines)
		let resolvedAlias = trimmedAlias.isEmpty ? trimmedId : trimmedAlias

		do {
			try await addTrustedPeer(identifier: trimmedId, alias: resolvedAlias)
			clearAddDrawerInputs()
			await loadPeers()
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	private func addTrustedPeer(identifier: String, alias: String) async throws {
		if let directoryEntry = try? await peerDirectoryLookup?.lookupPeer(userNameId: identifier) {
			try await addDirectoryPeer(identifier: identifier, alias: alias, entry: directoryEntry)
			return
		}

		if let existingPeer = peers.first(where: { $0.id == identifier }) {
			try await addExistingPeer(identifier: identifier, alias: alias, existingPeer: existingPeer)
			return
		}

		try await coreBridge.addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: String(repeating: "0", count: 64),
			isTrusted: true
		)
	}

	private func addDirectoryPeer(
		identifier: String,
		alias: String,
		entry: PeerDirectoryEntry
	) async throws {
		let resolvedAlias = alias == identifier ? entry.displayAlias : alias
		try await coreBridge.addPeer(
			identifier: identifier,
			alias: resolvedAlias,
			fingerprintHex: entry.fingerprintHex,
			isTrusted: true,
			avatarEmoji: TransferProtocolConstants.defaultAvatarEmoji,
			deviceName: entry.deviceName
		)
	}

	private func addExistingPeer(
		identifier: String,
		alias: String,
		existingPeer: PeerBridgeModel
	) async throws {
		let resolvedAlias = alias == identifier ? existingPeer.displayAlias : alias
		try await coreBridge.addPeer(
			identifier: identifier,
			alias: resolvedAlias,
			fingerprintHex: existingPeer.fingerprintHex,
			isTrusted: true,
			avatarEmoji: existingPeer.avatarEmoji,
			deviceName: existingPeer.deviceName
		)
	}

	private func clearAddDrawerInputs() {
		newUserIdInput = ""
		newUserAliasInput = ""
		isAddDrawerExpanded = false
	}

	private func requireAuthenticatedSession() -> Bool {
		guard !isAuthenticated else { return true }
		errorMessage = AuthError.authenticationRequired.errorDescription
		return false
	}

	private func applySessionState(_ session: AuthSessionState) async {
		isAuthenticated = session.isAuthenticated
		guard isAuthenticated else {
			resetSignedOutState()
			return
		}
		if errorMessage == AuthError.authenticationRequired.errorDescription {
			errorMessage = nil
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
