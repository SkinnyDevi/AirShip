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
			coreBridge: bridge,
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
			coreBridge: deviceABridge,
			authSessionProvider: authProvider,
			trustedContactsStore: sharedStore
		)
		let coordinatorB = TrustedContactsSyncCoordinator(
			coreBridge: deviceBBridge,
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
			return peersB.map(\.id) == ["USER_LAN_ONLY"] && peersB.allSatisfy { !$0.isSaved && !$0.isTrusted }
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
			coreBridge: bridge,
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
			coreBridge: bridge,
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
		XCTAssertFalse(finalPeers.contains { $0.id.caseInsensitiveCompare("USER_SELF_1") == .orderedSame })
		XCTAssertEqual(
			finalPeers.first(where: { $0.id == "USER_PEER_1" })?.fingerprintHex,
			realBonjourFingerprint
		)
	}
}
