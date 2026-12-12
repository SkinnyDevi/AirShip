import Foundation
import XCTest

@testable import AirShipKit

@MainActor
final class TrustedContactsStoreTests: XCTestCase {
	func testTrustedContactRecordNormalizationAndErrorDescriptions() {
		let record = TrustedContactRecord(
			peerIdentifier: "  USER_BOB_1  ",
			displayAlias: "   ",
			deviceName: "  Bob's iPhone 17 Pro  ",
			avatarEmoji: "  ",
			fingerprintHex: "  \(String(repeating: "a", count: 64))  ",
			isTrusted: true,
			linkedUid: "   "
		)

		let normalized = record.normalized()
		XCTAssertEqual(normalized.peerIdentifier, "USER_BOB_1")
		XCTAssertEqual(normalized.id, "USER_BOB_1")
		XCTAssertEqual(normalized.displayAlias, "USER_BOB_1")
		XCTAssertEqual(normalized.deviceName, "Bob's iPhone 17 Pro")
		XCTAssertEqual(normalized.avatarEmoji, TransferProtocolConstants.defaultAvatarEmoji)
		XCTAssertEqual(normalized.fingerprintHex, String(repeating: "a", count: 64))
		XCTAssertNil(normalized.linkedUid)

		let cases: [TrustedContactsError] = [
			.authenticationRequired,
			.invalidPeerIdentifier,
			.syncFailed("offline"),
			.deletionFailed("denied"),
		]
		for errorCase in cases {
			XCTAssertFalse((errorCase.errorDescription ?? "").isEmpty)
		}
	}

	func testInMemoryTrustedContactsStoreCrudValidationAndUidIsolation() async throws {
		let store = InMemoryTrustedContactsStore()

		do {
			try await store.upsertTrustedContact(
				uid: "uid-alice",
				contact: TrustedContactRecord(
					peerIdentifier: "   ",
					displayAlias: "Blank",
					fingerprintHex: String(repeating: "1", count: 64)
				)
			)
			XCTFail("Expected invalidPeerIdentifier error")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .invalidPeerIdentifier)
		}

		let bobContact = TrustedContactRecord(
			peerIdentifier: "USER_BOB",
			displayAlias: "  Bob  ",
			deviceName: "Pixel 9",
			avatarEmoji: "🦊",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: true,
			linkedUid: " uid-bob "
		)
		let carolContact = TrustedContactRecord(
			peerIdentifier: "USER_CAROL",
			displayAlias: "Alice Friend",
			fingerprintHex: String(repeating: "c", count: 64)
		)
		let otherAccountContact = TrustedContactRecord(
			peerIdentifier: "USER_DAN",
			displayAlias: "Dan",
			fingerprintHex: String(repeating: "d", count: 64)
		)

		try await store.upsertTrustedContact(uid: "uid-alice", contact: bobContact)
		try await store.upsertTrustedContact(uid: "uid-alice", contact: carolContact)
		try await store.upsertTrustedContact(uid: "uid-other", contact: otherAccountContact)

		let aliceContacts = store.currentContacts(uid: "uid-alice")
		XCTAssertEqual(aliceContacts.map(\.peerIdentifier), ["USER_CAROL", "USER_BOB"])
		XCTAssertEqual(aliceContacts.last?.displayAlias, "Bob")
		XCTAssertEqual(aliceContacts.last?.linkedUid, "uid-bob")
		XCTAssertEqual(store.currentContacts(uid: "uid-other").map(\.peerIdentifier), ["USER_DAN"])

		try await store.deleteTrustedContact(uid: "uid-alice", peerIdentifier: " USER_CAROL ")
		XCTAssertEqual(store.currentContacts(uid: "uid-alice").map(\.peerIdentifier), ["USER_BOB"])

		try await store.deleteAllTrustedContacts(uid: "uid-alice")
		XCTAssertTrue(store.currentContacts(uid: "uid-alice").isEmpty)
		XCTAssertEqual(store.currentContacts(uid: "uid-other").map(\.peerIdentifier), ["USER_DAN"])
	}

	func testInMemoryTrustedContactsStoreObservationStreamsSortedSnapshotsAndSimulatedErrors()
		async throws
	{
		let store = InMemoryTrustedContactsStore()
		let stream = store.observeTrustedContacts(uid: "uid-alice")
		var iterator = stream.makeAsyncIterator()

		let initial = await iterator.next()
		XCTAssertEqual(initial, [])

		try await store.upsertTrustedContact(
			uid: "uid-alice",
			contact: TrustedContactRecord(
				peerIdentifier: "USER_ZED",
				displayAlias: "Zed",
				fingerprintHex: String(repeating: "1", count: 64)
			)
		)
		let afterZed = await iterator.next()
		XCTAssertEqual(afterZed?.map(\.peerIdentifier), ["USER_ZED"])

		try await store.upsertTrustedContact(
			uid: "uid-alice",
			contact: TrustedContactRecord(
				peerIdentifier: "USER_AMY",
				displayAlias: "Amy",
				fingerprintHex: String(repeating: "2", count: 64)
			)
		)
		let afterAmy = await iterator.next()
		XCTAssertEqual(afterAmy?.map(\.peerIdentifier), ["USER_AMY", "USER_ZED"])

		try await store.deleteTrustedContact(uid: "uid-alice", peerIdentifier: "USER_ZED")
		let afterDelete = await iterator.next()
		XCTAssertEqual(afterDelete?.map(\.peerIdentifier), ["USER_AMY"])

		try await store.deleteAllTrustedContacts(uid: "uid-alice")
		let afterClear = await iterator.next()
		XCTAssertEqual(afterClear, [])

		store.setSimulatedError(TrustedContactsError.syncFailed("network down"))
		do {
			try await store.upsertTrustedContact(
				uid: "uid-alice",
				contact: TrustedContactRecord(
					peerIdentifier: "USER_AMY",
					displayAlias: "Amy",
					fingerprintHex: String(repeating: "2", count: 64)
				)
			)
			XCTFail("Expected simulated syncFailed error")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .syncFailed("network down"))
		}
	}
}

private final class ReconciliationCounter: @unchecked Sendable {
	private let lock = NSLock()
	private var count = 0

	func increment() {
		lock.withLock { count += 1 }
	}

	func currentCount() -> Int {
		lock.withLock { count }
	}
}

@MainActor
final class TrustedContactsSyncCoordinatorTests: XCTestCase {
	private func waitUntil(
		timeout: Duration = .milliseconds(500),
		condition: () async throws -> Bool
	) async throws {
		let deadline = ContinuousClock.now + timeout
		while ContinuousClock.now < deadline {
			if try await condition() {
				return
			}
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTFail("Timed out waiting for condition")
	}

	func testSignedOutCoordinatorRejectsMutationsWithAuthenticationRequired() async throws {
		let bridge = MockCoreBridge()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let store = InMemoryTrustedContactsStore()
		let coordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authProvider,
			trustedContactsStore: store
		)

		do {
			try await coordinator.syncUpsertContact(
				TrustedContactRecord(
					peerIdentifier: "USER_FRIEND",
					displayAlias: "Friend",
					fingerprintHex: String(repeating: "a", count: 64)
				)
			)
			XCTFail("Expected authenticationRequired")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .authenticationRequired)
		}

		do {
			try await coordinator.syncDeleteContact(peerIdentifier: "USER_FRIEND")
			XCTFail("Expected authenticationRequired")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .authenticationRequired)
		}

		do {
			try await coordinator.deleteAllContactsForAccount()
			XCTFail("Expected authenticationRequired")
		} catch let error as TrustedContactsError {
			XCTAssertEqual(error, .authenticationRequired)
		}
	}

	func testCrossDeviceSyncSignOutRevocationReloginAndRemoteDeletion() async throws {
		let sharedStore = InMemoryTrustedContactsStore()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let discoveredOnDeviceB = PeerBridgeModel(
			id: "USER_LAN_ONLY",
			displayAlias: "LAN Peer",
			fingerprintHex: String(repeating: "9", count: 64),
			isTrusted: false
		)
		let deviceABridge = MockCoreBridge(localUserNameId: "USER_DEVICE_A")
		let deviceBBridge = MockCoreBridge(
			localUserNameId: "USER_DEVICE_B",
			initialPeers: [discoveredOnDeviceB]
		)
		let deviceBReconcileCounter = ReconciliationCounter()

		let coordinatorA = TrustedContactsSyncCoordinator(
			identityPort: deviceABridge,
			peerDirectoryPort: deviceABridge,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedStore
		)
		let coordinatorB = TrustedContactsSyncCoordinator(
			identityPort: deviceBBridge,
			peerDirectoryPort: deviceBBridge,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedStore,
			onContactsReconciled: {
				deviceBReconcileCounter.increment()
			}
		)

		let observerTaskA = Task { await coordinatorA.startObservingAuthSession() }
		let observerTaskB = Task { await coordinatorB.startObservingAuthSession() }
		defer {
			observerTaskA.cancel()
			observerTaskB.cancel()
		}

		let account = AuthenticatedAccount(uid: "uid-cris", email: "cris@airship.app")
		authProvider.updateSession(.signedIn(account))

		try await coordinatorA.syncUpsertContact(
			TrustedContactRecord(
				peerIdentifier: "USER_FRIEND_1",
				displayAlias: "Friend One",
				deviceName: "iPhone 17 Pro",
				avatarEmoji: "🛸",
				fingerprintHex: String(repeating: "f", count: 64),
				isTrusted: true,
				linkedUid: "uid-friend"
			)
		)

		try await waitUntil {
			let peersB = try await deviceBBridge.listPeers()
			return peersB.contains { $0.id == "USER_FRIEND_1" && $0.isTrusted && $0.isSaved }
		}
		let peersBAfterAdd = try await deviceBBridge.listPeers()
		let syncedFriend = try XCTUnwrap(peersBAfterAdd.first { $0.id == "USER_FRIEND_1" })
		XCTAssertEqual(syncedFriend.displayAlias, "Friend One")
		XCTAssertEqual(syncedFriend.deviceName, "iPhone 17 Pro")
		XCTAssertEqual(syncedFriend.avatarEmoji, "🛸")
		XCTAssertGreaterThanOrEqual(deviceBReconcileCounter.currentCount(), 1)

		authProvider.updateSession(.signedOut)
		try await waitUntil {
			let peersB = try await deviceBBridge.listPeers()
			return peersB.map(\.id) == ["USER_LAN_ONLY"]
				&& peersB.allSatisfy { !$0.isSaved && !$0.isTrusted }
		}

		authProvider.updateSession(.signedIn(account))
		try await waitUntil {
			let peersB = try await deviceBBridge.listPeers()
			return peersB.contains { $0.id == "USER_FRIEND_1" && $0.isTrusted && $0.isSaved }
		}

		try await coordinatorA.syncDeleteContact(peerIdentifier: "USER_FRIEND_1")
		try await waitUntil {
			let peersB = try await deviceBBridge.listPeers()
			return peersB.map(\.id) == ["USER_LAN_ONLY"]
		}
	}

	func testAccountDeletionAndRecreationDoesNotInheritPreviousTrustedPeers() async throws {
		let sharedStore = InMemoryTrustedContactsStore()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let bridge = MockCoreBridge(localUserNameId: "USER_IOS_1")
		let coordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedStore
		)
		let observerTask = Task { await coordinator.startObservingAuthSession() }
		defer { observerTask.cancel() }

		let firstAccount = AuthenticatedAccount(uid: "uid-account-1", email: "cris@airship.app")
		authProvider.updateSession(.signedIn(firstAccount))
		try await coordinator.syncUpsertContact(
			TrustedContactRecord(
				peerIdentifier: "USER_TRUSTED_OLD",
				displayAlias: "Old Friend",
				fingerprintHex: String(repeating: "a", count: 64),
				isTrusted: true
			)
		)
		try await waitUntil {
			let peers = try await bridge.listPeers()
			return peers.contains { $0.id == "USER_TRUSTED_OLD" && $0.isTrusted }
		}

		try await coordinator.deleteAllContactsForAccount()
		XCTAssertTrue(sharedStore.currentContacts(uid: "uid-account-1").isEmpty)
		let peersAfterDelete = try await bridge.listPeers()
		XCTAssertTrue(peersAfterDelete.isEmpty)

		authProvider.updateSession(.signedOut)
		let secondAccount = AuthenticatedAccount(uid: "uid-account-2", email: "cris@airship.app")
		authProvider.updateSession(.signedIn(secondAccount))
		try await Task.sleep(for: .milliseconds(30))
		let peersAfterRecreate = try await bridge.listPeers()
		XCTAssertTrue(peersAfterRecreate.isEmpty)
	}

	func testCoordinatorFiltersSelfAndPreservesLocalBonjourFingerprintOverPlaceholder() async throws {
		let sharedStore = InMemoryTrustedContactsStore()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let realBonjourFingerprint = String(repeating: "e", count: 64)
		let discoveredPeer = PeerBridgeModel(
			id: "USER_PEER_1",
			displayAlias: "Peer One",
			fingerprintHex: realBonjourFingerprint,
			isTrusted: false
		)
		let bridge = MockCoreBridge(
			localUserNameId: "USER_SELF_1",
			initialPeers: [discoveredPeer]
		)

		let coordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedStore
		)
		let observerTask = Task { await coordinator.startObservingAuthSession() }
		defer { observerTask.cancel() }

		let account = AuthenticatedAccount(uid: "uid-self-test", email: "self@airship.app")
		authProvider.updateSession(.signedIn(account))
		try await waitUntil {
			let peers = try await bridge.listPeers()
			return peers.map(\.id) == ["USER_PEER_1"] && peers.first?.isTrusted == false
		}

		try await sharedStore.upsertTrustedContact(
			uid: "uid-self-test",
			contact: TrustedContactRecord(
				peerIdentifier: "user_self_1",
				displayAlias: "My Own Device",
				fingerprintHex: String(repeating: "1", count: 64),
				isTrusted: true
			)
		)
		try await sharedStore.upsertTrustedContact(
			uid: "uid-self-test",
			contact: TrustedContactRecord(
				peerIdentifier: "USER_PEER_1",
				displayAlias: "Peer One Cloud",
				fingerprintHex: String(repeating: "0", count: 64),
				isTrusted: true
			)
		)

		try await waitUntil {
			let peers = try await bridge.listPeers()
			return peers.first(where: { $0.id == "USER_PEER_1" })?.isTrusted == true
		}
		let finalPeers = try await bridge.listPeers()
		XCTAssertFalse(
			finalPeers.contains { $0.id.caseInsensitiveCompare("USER_SELF_1") == .orderedSame })
		XCTAssertEqual(
			finalPeers.first(where: { $0.id == "USER_PEER_1" })?.fingerprintHex,
			realBonjourFingerprint
		)
	}
}

@MainActor
final class TrustListCloudSyncIntegrationTests: XCTestCase {
	private func makeIsolatedAccountStore(
		defaultUsernameProvider: @escaping @Sendable () -> String
	) -> LocalUserAccountStore {
		let suiteName = "airship.trusted.contacts.test.\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		return LocalUserAccountStore(
			suiteName: suiteName,
			defaultUsernameProvider: defaultUsernameProvider
		)
	}

	private func waitUntil(
		timeout: Duration = .milliseconds(500),
		condition: () async throws -> Bool
	) async throws {
		let deadline = ContinuousClock.now + timeout
		while ContinuousClock.now < deadline {
			if try await condition() {
				return
			}
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTFail("Timed out waiting for condition")
	}

	func testTrustListRejectsAddingOwnDeviceAndExcludesLocalDeviceFromFilteredPeers() async throws {
		let selfPeer = PeerBridgeModel(
			id: "USER_SELF_9",
			displayAlias: "My Phone",
			fingerprintHex: String(repeating: "1", count: 64),
			isTrusted: true
		)
		let remotePeer = PeerBridgeModel(
			id: "USER_REMOTE_1",
			displayAlias: "Remote Peer",
			fingerprintHex: String(repeating: "2", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(
			localUserNameId: "USER_SELF_9",
			initialPeers: [selfPeer, remotePeer]
		)
		let account = AuthenticatedAccount(uid: "uid-1", email: "user@airship.app")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)

		await viewModel.loadPeers()
		XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["USER_REMOTE_1"])

		viewModel.newUserIdInput = "user_self_9"
		viewModel.requestAddUserConfirmation()
		XCTAssertNil(viewModel.pendingConfirmation)
		XCTAssertEqual(viewModel.errorMessage, "You cannot add your own device to the trust list.")

		viewModel.dismissError()
		await viewModel.submitNewUser()
		XCTAssertEqual(viewModel.errorMessage, "You cannot add your own device to the trust list.")
	}

	func testTrustListManualAddSyncsPeerDirectoryMetadataToSecondDevice() async throws {
		let sharedContactsStore = InMemoryTrustedContactsStore()
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let directory = InMemoryDeviceRegistry(authSessionProvider: authProvider)

		let remoteAccount = AuthenticatedAccount(uid: "uid-bob", email: "bob@airship.app")
		authProvider.updateSession(.signedIn(remoteAccount))
		try await directory.registerOrUpdateCurrentDevice(
			RegisteredDeviceRecord(
				userNameId: "USER_DIR_BOB",
				deviceName: "Bob's iPhone 17 Pro",
				displayAlias: "Bob Cloud",
				avatarEmoji: "🦊",
				fingerprintHex: String(repeating: "f", count: 64),
				publicKeyBase64: "pk_bob",
				ownerUid: "uid-bob"
			)
		)

		let aliceAccount = AuthenticatedAccount(uid: "uid-alice", email: "alice@airship.app")
		authProvider.updateSession(.signedIn(aliceAccount))

		let bridgeA = MockCoreBridge(localUserNameId: "USER_ALICE_A")
		let bridgeB = MockCoreBridge(localUserNameId: "USER_ALICE_B")
		let coordinatorA = TrustedContactsSyncCoordinator(
			identityPort: bridgeA,
			peerDirectoryPort: bridgeA,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedContactsStore
		)
		let coordinatorB = TrustedContactsSyncCoordinator(
			identityPort: bridgeB,
			peerDirectoryPort: bridgeB,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedContactsStore
		)

		let observerA = Task { await coordinatorA.startObservingAuthSession() }
		let observerB = Task { await coordinatorB.startObservingAuthSession() }
		defer {
			observerA.cancel()
			observerB.cancel()
		}

		let trustListA = TrustListViewModel(
			identityPort: bridgeA,
			peerDirectoryPort: bridgeA,
			networkTransportPort: bridgeA,
			authSessionProvider: authProvider,
			peerDirectoryLookup: directory,
			trustedContactsCoordinator: coordinatorA
		)
		let trustListB = TrustListViewModel(
			identityPort: bridgeB,
			peerDirectoryPort: bridgeB,
			networkTransportPort: bridgeB,
			authSessionProvider: authProvider,
			trustedContactsCoordinator: coordinatorB
		)
		await coordinatorB.setOnContactsReconciled {
			await trustListB.loadPeers()
		}

		trustListA.newUserIdInput = "USER_DIR_BOB"
		await trustListA.submitNewUser()

		let storedRecords = sharedContactsStore.currentContacts(uid: "uid-alice")
		XCTAssertEqual(storedRecords.count, 1)
		XCTAssertEqual(storedRecords.first?.linkedUid, "uid-bob")
		XCTAssertEqual(storedRecords.first?.displayAlias, "Bob Cloud")
		XCTAssertEqual(storedRecords.first?.avatarEmoji, "🦊")
		XCTAssertEqual(storedRecords.first?.deviceName, "Bob's iPhone 17 Pro")
		XCTAssertEqual(storedRecords.first?.fingerprintHex, String(repeating: "f", count: 64))

		try await waitUntil {
			trustListB.peers.contains { $0.id == "USER_DIR_BOB" && $0.isTrusted }
		}
		let syncedOnB = try XCTUnwrap(trustListB.peers.first { $0.id == "USER_DIR_BOB" })
		XCTAssertEqual(syncedOnB.displayAlias, "Bob Cloud")
		XCTAssertEqual(syncedOnB.avatarEmoji, "🦊")
		XCTAssertEqual(syncedOnB.deviceName, "Bob's iPhone 17 Pro")
	}

	func testToggleTrustSyncsUpsertDeleteAndSurfacesCloudSyncErrors() async throws {
		let nearbyPeer = PeerBridgeModel(
			id: "USER_NEARBY_2",
			displayAlias: "Carol",
			fingerprintHex: String(repeating: "c", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(localUserNameId: "USER_LOCAL_1", initialPeers: [nearbyPeer])
		let account = AuthenticatedAccount(uid: "uid-alice", email: "alice@airship.app")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let store = InMemoryTrustedContactsStore()
		let coordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authProvider,
			trustedContactsStore: store
		)
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			trustedContactsCoordinator: coordinator
		)

		await viewModel.loadPeers()
		await viewModel.toggleTrust(for: nearbyPeer)
		XCTAssertEqual(store.currentContacts(uid: "uid-alice").map(\.peerIdentifier), ["USER_NEARBY_2"])
		XCTAssertEqual(viewModel.peers.first?.isTrusted, true)

		let trustedPeer = try XCTUnwrap(viewModel.peers.first)
		await viewModel.toggleTrust(for: trustedPeer)
		XCTAssertTrue(store.currentContacts(uid: "uid-alice").isEmpty)
		XCTAssertEqual(viewModel.peers.first?.isTrusted, false)

		store.setSimulatedError(TrustedContactsError.syncFailed("quota exceeded"))
		await viewModel.toggleTrust(for: nearbyPeer)
		XCTAssertEqual(
			viewModel.errorMessage,
			TrustedContactsError.syncFailed("quota exceeded").errorDescription
		)
		XCTAssertEqual(viewModel.peers.first?.isTrusted, true)
	}

	func testTrustListTagsOwnAccountDevicesAndRefreshesDiscovery() async throws {
		let ownOtherDevice = PeerBridgeModel(
			id: "USER_IPAD_OWN",
			displayAlias: "Alice iPad",
			fingerprintHex: String(repeating: "4", count: 64),
			isTrusted: false
		)
		let friendDevice = PeerBridgeModel(
			id: "USER_FRIEND_2",
			displayAlias: "Bob",
			fingerprintHex: String(repeating: "5", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(
			localUserNameId: "USER_IPHONE_OWN",
			initialPeers: [ownOtherDevice, friendDevice]
		)
		let account = AuthenticatedAccount(uid: "uid-alice", email: "alice@airship.app")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let registry = InMemoryDeviceRegistry(authSessionProvider: authProvider)
		try await registry.registerOrUpdateCurrentDevice(
			RegisteredDeviceRecord(
				userNameId: "USER_IPAD_OWN",
				deviceName: "iPad Pro",
				displayAlias: "Alice iPad",
				fingerprintHex: String(repeating: "4", count: 64),
				publicKeyBase64: "pk_ipad",
				ownerUid: "uid-alice"
			)
		)

		let deviceCoordinator = AccountDeviceRegistryCoordinator(
			identityPort: bridge,
			authSessionProvider: authProvider,
			deviceRegistry: registry
		)
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			ownAccountDeviceProvider: deviceCoordinator
		)

		let deviceObserver = Task { await deviceCoordinator.startObservingAuthSession() }
		let ownIdObserver = Task { await viewModel.startObservingOwnAccountDevices() }
		defer {
			deviceObserver.cancel()
			ownIdObserver.cancel()
		}

		await viewModel.refreshPeers()
		try await waitUntil {
			viewModel.peers.first(where: { $0.id == "USER_IPAD_OWN" })?.isOwnAccountDevice == true
		}
		XCTAssertEqual(
			viewModel.peers.first(where: { $0.id == "USER_FRIEND_2" })?.isOwnAccountDevice,
			false
		)
		XCTAssertEqual(bridge.recordedRefreshDiscoveryCallCount(), 1)
	}

	func testSettingsSignOutAndDeleteAccountCleanupRevokesAndDeletesCloudContacts() async throws {
		let account = AuthenticatedAccount(
			uid: "uid-cris",
			email: "cris@airship.app",
			displayName: "Cris"
		)
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(
					email: "cris@airship.app",
					password: "Password1!",
					account: account
				)
			],
			initialSession: .signedIn(account)
		)
		let bridge = MockCoreBridge(localUserNameId: "USER_IOS_MAIN")
		let registry = InMemoryDeviceRegistry(authSessionProvider: authService)
		let contactsStore = InMemoryTrustedContactsStore()
		let deviceCoordinator = AccountDeviceRegistryCoordinator(
			identityPort: bridge,
			authSessionProvider: authService,
			deviceRegistry: registry
		)
		let contactsCoordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authService,
			trustedContactsStore: contactsStore
		)
		let contactsObserver = Task { await contactsCoordinator.startObservingAuthSession() }
		defer { contactsObserver.cancel() }

		let accountStore = makeIsolatedAccountStore { bridge.getLocalDisplayAlias() }
		let settings = UserSettingsViewModel(
			accountStore: accountStore,
			identitySynchronizer: CoreBridgeIdentitySynchronizer(identityPort: bridge),
			authSessionProvider: authService,
			authService: authService,
			trustRevoker: CoreBridgeTrustRevoker(peerDirectoryPort: bridge),
			onBeforeSignOut: {
				await deviceCoordinator.unregisterCurrentDeviceAndClear()
				await contactsCoordinator.revokeLocalSavedPeers()
			},
			onBeforeAccountDeletion: {
				try await contactsCoordinator.deleteAllContactsForAccount()
				try await deviceCoordinator.deleteAllAccountDevicesAndClear()
			}
		)

		let trustList = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authService,
			trustedContactsCoordinator: contactsCoordinator
		)
		trustList.newUserIdInput = "USER_TRUSTED_CLOUD"
		await trustList.submitNewUser()
		XCTAssertEqual(contactsStore.currentContacts(uid: "uid-cris").count, 1)

		await settings.signOut()
		let peersAfterSignOut = try await bridge.listPeers()
		XCTAssertTrue(peersAfterSignOut.isEmpty)
		XCTAssertEqual(contactsStore.currentContacts(uid: "uid-cris").count, 1)

		_ = try await authService.signIn(email: "cris@airship.app", password: "Password1!")
		try await waitUntil {
			let peers = try await bridge.listPeers()
			return peers.map(\.id) == ["USER_TRUSTED_CLOUD"]
		}

		await settings.deleteAccount(reauthenticationPassword: "Password1!")
		XCTAssertTrue(settings.didDeleteAccount)
		XCTAssertTrue(contactsStore.currentContacts(uid: "uid-cris").isEmpty)
		let peersAfterDelete = try await bridge.listPeers()
		XCTAssertTrue(peersAfterDelete.isEmpty)
	}
}
