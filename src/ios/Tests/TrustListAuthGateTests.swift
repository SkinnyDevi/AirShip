import XCTest

@testable import AirShipKit

// -----------------------------------------------------------------------------
// 1. Trust List Auth Gate Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

@MainActor
final class TrustListAuthGateTests: XCTestCase {
	private func makeBridgeWithSamplePeer() -> MockCoreBridge {
		MockCoreBridge(
			initialPeers: [
				PeerBridgeModel(
					id: "USER_PEER_1",
					displayAlias: "Alice Phone",
					fingerprintHex: String(repeating: "1", count: 64),
					isTrusted: false
				)
			]
		)
	}

	func testAuthSessionStateAndErrorDescriptions() {
		let signedOut = AuthSessionState.signedOut
		XCTAssertFalse(signedOut.isAuthenticated)

		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let signedIn = AuthSessionState.signedIn(account)
		XCTAssertTrue(signedIn.isAuthenticated)

		let errorDescription = AuthError.authenticationRequired.errorDescription ?? ""
		XCTAssertFalse(errorDescription.isEmpty)
	}

	func testTrustListWhenSignedOutHidesPeersAndBlocksAllMutations() async throws {
		let bridge = makeBridgeWithSamplePeer()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let viewModel = TrustListViewModel(coreBridge: bridge, authSessionProvider: authProvider)
		let existingPeers = try await bridge.listPeers()
		let existingPeer = try XCTUnwrap(existingPeers.first)

		XCTAssertFalse(viewModel.isAuthenticated)

		await viewModel.loadPeers()
		XCTAssertTrue(viewModel.peers.isEmpty)

		viewModel.toggleAddDrawer()
		XCTAssertFalse(viewModel.isAddDrawerExpanded)
		XCTAssertEqual(viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)

		viewModel.dismissError()
		XCTAssertNil(viewModel.errorMessage)

		viewModel.newUserIdInput = "USER_NEW"
		await viewModel.submitNewUser()
		let peersAfterAdd = try await bridge.listPeers()
		XCTAssertEqual(peersAfterAdd.count, 1)
		XCTAssertEqual(viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)

		await viewModel.toggleTrust(for: existingPeer)
		let peersAfterToggle = try await bridge.listPeers()
		XCTAssertEqual(peersAfterToggle.first?.isTrusted, false)
		XCTAssertEqual(viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)

		await viewModel.removePeer(peer: existingPeer)
		let peersAfterRemove = try await bridge.listPeers()
		XCTAssertEqual(peersAfterRemove.count, 1)
		XCTAssertEqual(viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)
	}

	func testTrustListSessionTransitionUnlocksOnSignInAndClearsOnSignOut() async throws {
		let bridge = makeBridgeWithSamplePeer()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let viewModel = TrustListViewModel(coreBridge: bridge, authSessionProvider: authProvider)
		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.peers.isEmpty)

		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		authProvider.updateSession(.signedIn(account))
		try await Task.sleep(for: .milliseconds(30))

		XCTAssertTrue(viewModel.isAuthenticated)
		XCTAssertEqual(viewModel.peers.count, 1)
		XCTAssertNil(viewModel.errorMessage)

		viewModel.searchQuery = "Alice"
		viewModel.newUserIdInput = "USER_X"
		viewModel.newUserAliasInput = "X"
		viewModel.toggleAddDrawer()
		XCTAssertTrue(viewModel.isAddDrawerExpanded)

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(30))

		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.peers.isEmpty)
		XCTAssertFalse(viewModel.isAddDrawerExpanded)
		XCTAssertTrue(viewModel.searchQuery.isEmpty)
		XCTAssertTrue(viewModel.newUserIdInput.isEmpty)
		XCTAssertTrue(viewModel.newUserAliasInput.isEmpty)
	}

	func testTrustListRefreshesPeersWhenDiscoveredPeerAliasChanges() async throws {
		let fingerprint = String(repeating: "2", count: 64)
		let bridge = MockCoreBridge()
		try await bridge.addPeer(
			identifier: "USER_SIM_PEER",
			alias: "iPhone 18 Pro Max",
			fingerprintHex: fingerprint,
			isTrusted: true
		)
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let viewModel = TrustListViewModel(coreBridge: bridge, authSessionProvider: authProvider)

		let peerObserverTask = Task { await viewModel.startObservingDiscoveredPeers() }
		defer { peerObserverTask.cancel() }

		await viewModel.loadPeers()
		XCTAssertEqual(viewModel.peers.first?.displayAlias, "iPhone 18 Pro Max")

		bridge.emitPeerSnapshot([
			PeerBridgeModel(
				id: "USER_SIM_PEER",
				displayAlias: "SimUsername",
				fingerprintHex: fingerprint,
				isTrusted: false,
				avatarEmoji: "🛸"
			)
		])
		try await Task.sleep(for: .milliseconds(30))

		XCTAssertEqual(viewModel.peers.first?.displayAlias, "SimUsername")
		XCTAssertEqual(viewModel.peers.first?.avatarEmoji, "🛸")
		XCTAssertEqual(viewModel.peers.first?.isTrusted, true)
	}

	func testSocialIdBannerCopyAndRefreshBehavior() async throws {
		let bridge = MockCoreBridge(localUserNameId: "USER_AB12CD34")
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let spyClipboard = SpyClipboardWriter()
		let viewModel = TrustListViewModel(
			coreBridge: bridge,
			authSessionProvider: authProvider,
			clipboardWriter: spyClipboard
		)
		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		XCTAssertEqual(viewModel.localUserNameId, "USER_AB12CD34")

		viewModel.copySocialId()
		XCTAssertTrue(spyClipboard.writtenValues.isEmpty)
		XCTAssertFalse(viewModel.didCopySocialId)
		XCTAssertEqual(viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)

		authProvider.updateSession(.signedIn(account))
		try await Task.sleep(for: .milliseconds(30))

		viewModel.copySocialId()
		XCTAssertEqual(spyClipboard.writtenValues, ["USER_AB12CD34"])
		XCTAssertTrue(viewModel.didCopySocialId)

		try await bridge.resetLocalIdentity()
		viewModel.refreshIdentity()
		XCTAssertEqual(viewModel.localUserNameId, "USER_RESET")

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertFalse(viewModel.didCopySocialId)
	}

	func testTrustListFilterMetadataAndFilteringBehavior() async throws {
		XCTAssertEqual(TrustListFilter.all.title, "All")
		XCTAssertEqual(TrustListFilter.all.systemImageName, "person.2.fill")
		XCTAssertEqual(TrustListFilter.trusted.title, "Trusted")
		XCTAssertEqual(TrustListFilter.trusted.systemImageName, "heart.fill")
		XCTAssertEqual(TrustListFilter.nearby.title, "Nearby")
		XCTAssertEqual(TrustListFilter.nearby.systemImageName, "wifi")

		let nearbyUntrusted = PeerBridgeModel(
			id: "USER_NEARBY_1",
			displayAlias: "Nearby Bob",
			fingerprintHex: String(repeating: "a", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(initialPeers: [nearbyUntrusted])
		try await bridge.addPeer(
			identifier: "USER_OFFLINE_TRUSTED",
			alias: "Offline Alice",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: true
		)
		try await bridge.addPeer(
			identifier: "USER_OFFLINE_UNTRUSTED",
			alias: "Offline Charlie",
			fingerprintHex: String(repeating: "c", count: 64),
			isTrusted: false
		)

		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let viewModel = TrustListViewModel(coreBridge: bridge, authSessionProvider: authProvider)
		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		await viewModel.loadPeers()
		XCTAssertEqual(viewModel.selectedFilter, .all)
		XCTAssertEqual(
			Set(viewModel.filteredPeers.map(\.id)),
			["USER_NEARBY_1", "USER_OFFLINE_TRUSTED", "USER_OFFLINE_UNTRUSTED"]
		)

		viewModel.selectedFilter = .trusted
		XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["USER_OFFLINE_TRUSTED"])

		viewModel.selectedFilter = .nearby
		XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["USER_NEARBY_1"])

		viewModel.selectedFilter = .all
		viewModel.searchQuery = "Offline"
		XCTAssertEqual(
			Set(viewModel.filteredPeers.map(\.id)),
			["USER_OFFLINE_TRUSTED", "USER_OFFLINE_UNTRUSTED"]
		)

		viewModel.selectedFilter = .trusted
		XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["USER_OFFLINE_TRUSTED"])

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(viewModel.selectedFilter, .all)
		XCTAssertTrue(viewModel.nearbyPeerIds.isEmpty)
	}

	func testTrustListConfirmationDialogsForAddTrustAndRemove() async throws {
		let bridge = MockCoreBridge()
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let viewModel = TrustListViewModel(coreBridge: bridge, authSessionProvider: authProvider)
		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		viewModel.newUserIdInput = "USER_NEW_1"
		viewModel.requestAddUserConfirmation()
		XCTAssertNil(viewModel.pendingConfirmation)
		XCTAssertEqual(viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)

		authProvider.updateSession(.signedIn(account))
		try await Task.sleep(for: .milliseconds(30))

		viewModel.newUserIdInput = "USER_NEW_1"
		viewModel.newUserAliasInput = "Bob"
		viewModel.requestAddUserConfirmation()
		XCTAssertEqual(
			viewModel.pendingConfirmation,
			.addUser(identifier: "USER_NEW_1", alias: "Bob")
		)
		XCTAssertEqual(viewModel.pendingConfirmation?.isDestructive, false)

		viewModel.cancelPendingConfirmation()
		XCTAssertNil(viewModel.pendingConfirmation)
		XCTAssertTrue(viewModel.peers.isEmpty)

		viewModel.requestAddUserConfirmation()
		await viewModel.confirmPendingAction()
		XCTAssertNil(viewModel.pendingConfirmation)
		XCTAssertEqual(viewModel.peers.count, 1)
		let addedPeer = try XCTUnwrap(viewModel.peers.first)
		XCTAssertFalse(addedPeer.isTrusted)

		viewModel.requestToggleTrustConfirmation(for: addedPeer)
		XCTAssertEqual(viewModel.pendingConfirmation, .toggleTrust(addedPeer))
		XCTAssertEqual(viewModel.pendingConfirmation?.confirmButtonTitle, "Trust")
		XCTAssertEqual(viewModel.pendingConfirmation?.isDestructive, false)
		await viewModel.confirmPendingAction()
		let trustedPeer = try XCTUnwrap(viewModel.peers.first)
		XCTAssertTrue(trustedPeer.isTrusted)

		viewModel.requestToggleTrustConfirmation(for: trustedPeer)
		XCTAssertEqual(viewModel.pendingConfirmation?.confirmButtonTitle, "Remove Trust")
		XCTAssertEqual(viewModel.pendingConfirmation?.isDestructive, true)
		viewModel.cancelPendingConfirmation()
		XCTAssertEqual(viewModel.peers.first?.isTrusted, true)

		viewModel.requestRemovePeerConfirmation(for: trustedPeer)
		XCTAssertEqual(viewModel.pendingConfirmation, .removePeer(trustedPeer))
		XCTAssertEqual(viewModel.pendingConfirmation?.confirmButtonTitle, "Remove")
		XCTAssertEqual(viewModel.pendingConfirmation?.isDestructive, true)
		await viewModel.confirmPendingAction()
		XCTAssertTrue(viewModel.peers.isEmpty)

		try await bridge.addPeer(
			identifier: "USER_KEEP",
			alias: "Keep",
			fingerprintHex: String(repeating: "d", count: 64),
			isTrusted: false
		)
		await viewModel.loadPeers()
		let peerToCancel = try XCTUnwrap(viewModel.peers.first)
		viewModel.requestRemovePeerConfirmation(for: peerToCancel)
		XCTAssertNotNil(viewModel.pendingConfirmation)

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertNil(viewModel.pendingConfirmation)
	}

	func testConfirmActionExecutesEvenWhenAlertDismissesBeforeTaskRuns() async throws {
		let discoveredPeer = PeerBridgeModel(
			id: "USER_DISCOVERED",
			displayAlias: "Nearby Device",
			fingerprintHex: String(repeating: "e", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(initialPeers: [discoveredPeer])
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let viewModel = TrustListViewModel(coreBridge: bridge, authSessionProvider: authProvider)

		await viewModel.loadPeers()
		viewModel.requestToggleTrustConfirmation(for: discoveredPeer)
		let action = try XCTUnwrap(viewModel.pendingConfirmation)

		let confirmTask = Task { await viewModel.confirmAction(action) }
		viewModel.cancelPendingConfirmation()
		await confirmTask.value

		XCTAssertNil(viewModel.pendingConfirmation)
		XCTAssertEqual(viewModel.peers.first?.isTrusted, true)
	}
}

@MainActor
private final class SpyClipboardWriter: ClipboardWriting, @unchecked Sendable {
	private(set) var writtenValues: [String] = []

	func writePlainText(_ text: String) {
		writtenValues.append(text)
	}
}
