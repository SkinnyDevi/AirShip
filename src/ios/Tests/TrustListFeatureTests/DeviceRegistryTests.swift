import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTrustList
@testable import FeatureTransfer
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

private final class StubDeviceTestAccountStore: UserAccountStoring, @unchecked Sendable {
	private let lock = NSLock()
	private var profile: UserAccountProfile

	init(
		initialProfile: UserAccountProfile = UserAccountProfile(
			username: "FelixCloud",
			email: "felix@example.com",
			avatarEmoji: "🚀"
		)
	) {
		self.profile = initialProfile
	}

	func fetchCurrentProfile() async throws -> UserAccountProfile {
		lock.withLock { profile }
	}

	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		lock.withLock {
			profile = profile.updatingUsername(updatedUsername)
			return profile
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		lock.withLock {
			profile = profile.updatingAvatarEmoji(updatedEmoji)
			return profile
		}
	}

	func deleteAccount() async throws {
		lock.withLock {
			profile = UserAccountProfile(
				username: "DefaultUser",
				email: "",
				avatarEmoji: UserAccountDefaults.defaultAvatarEmoji
			)
		}
	}
}

@MainActor
final class DeviceRegistryTests: XCTestCase {
	func testInMemoryDeviceRegistryAuthGateCrudAndLookup() async throws {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let registry = InMemoryDeviceRegistry(authSessionProvider: authProvider)
		let sampleRecord = RegisteredDeviceRecord(
			userNameId: "USER_IPHONE_1",
			deviceName: "Felix's iPhone 18 Pro Max",
			displayAlias: "Felix",
			fingerprintHex: String(repeating: "a", count: 64),
			publicKeyBase64: "pk1",
			ownerUid: "uid-felix"
		)

		do {
			try await registry.registerOrUpdateCurrentDevice(sampleRecord)
			XCTFail("Expected authenticationRequired when signed out")
		} catch let error as DeviceRegistryError {
			XCTAssertEqual(error, .authenticationRequired)
		}

		do {
			_ = try await registry.lookupPeer(userNameId: "USER_IPHONE_1")
			XCTFail("Expected authenticationRequired lookup when signed out")
		} catch let error as DeviceRegistryError {
			XCTAssertEqual(error, .authenticationRequired)
		}

		authProvider.updateSession(
			.signedIn(AuthenticatedAccount(uid: "uid-felix", email: "felix@example.com"))
		)
		try await registry.registerOrUpdateCurrentDevice(sampleRecord)
		let secondRecord = RegisteredDeviceRecord(
			userNameId: "USER_IPAD_1",
			deviceName: "Felix's iPad Pro",
			displayAlias: "Felix",
			fingerprintHex: String(repeating: "b", count: 64),
			publicKeyBase64: "pk2",
			ownerUid: "uid-felix"
		)
		try await registry.registerOrUpdateCurrentDevice(secondRecord)

		let fetched = try await registry.fetchAccountDevices()
		XCTAssertEqual(fetched.map(\.userNameId), ["USER_IPAD_1", "USER_IPHONE_1"])

		let directoryEntry = try await registry.lookupPeer(userNameId: "USER_IPHONE_1")
		XCTAssertEqual(directoryEntry?.ownerUid, "uid-felix")
		XCTAssertEqual(directoryEntry?.deviceName, "Felix's iPhone 18 Pro Max")
		XCTAssertEqual(directoryEntry?.fingerprintHex, String(repeating: "a", count: 64))

		try await registry.removeDevice(userNameId: "USER_IPHONE_1")
		let afterRemove = try await registry.fetchAccountDevices()
		XCTAssertEqual(afterRemove.map(\.userNameId), ["USER_IPAD_1"])
		let removedEntry = try await registry.lookupPeer(userNameId: "USER_IPHONE_1")
		XCTAssertNil(removedEntry)

		try await registry.deleteAllAccountDevices()
		let afterDeleteAll = try await registry.fetchAccountDevices()
		XCTAssertTrue(afterDeleteAll.isEmpty)
		let deletedIpadEntry = try await registry.lookupPeer(userNameId: "USER_IPAD_1")
		XCTAssertNil(deletedIpadEntry)
	}

	func testAccountDeviceCoordinatorSyncsObservesAndMarksOwnDevices() async throws {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let accountStore = StubDeviceTestAccountStore()
		let registry = InMemoryDeviceRegistry(authSessionProvider: authProvider)
		let otherDevice = RegisteredDeviceRecord(
			userNameId: "USER_OTHER_MAC",
			deviceName: "MacBook Pro",
			displayAlias: "FelixCloud",
			fingerprintHex: String(repeating: "2", count: 64),
			publicKeyBase64: "pk_mac",
			ownerUid: "uid-felix"
		)

		let bridge = MockCoreBridge(
			localUserNameId: "USER_THIS_IPHONE",
			localDisplayAlias: "LocalAlias",
			localAvatarEmoji: "😊",
			localDeviceName: "iPhone 18 Pro"
		)
		let coordinator = AccountDeviceRegistryCoordinator(
			identityPort: bridge,
			authSessionProvider: authProvider,
			accountReader: accountStore,
			deviceRegistry: registry
		)
		let observerTask = Task { await coordinator.startObservingAuthSession() }
		defer { observerTask.cancel() }

		let nearbyOther = PeerBridgeModel(
			id: "USER_OTHER_MAC",
			displayAlias: "FelixCloud",
			fingerprintHex: String(repeating: "2", count: 64),
			isTrusted: false,
			deviceName: "MacBook Pro"
		)
		let strangerPeer = PeerBridgeModel(
			id: "USER_STRANGER",
			displayAlias: "Alice",
			fingerprintHex: String(repeating: "3", count: 64),
			isTrusted: false,
			deviceName: "Alice's iPhone"
		)
		bridge.emitPeerSnapshot([nearbyOther, strangerPeer])

		let selector = NearbyPeerSelectorViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagedItems: [],
			ownDeviceProvider: coordinator
		)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			accountReader: accountStore,
			ownDeviceProvider: coordinator
		)
		let selectorObserver = Task { await selector.startObservingNearbyPeers() }
		let receiveObserver = Task { await receiveViewModel.startObservingNearbyPeers() }
		defer {
			selectorObserver.cancel()
			receiveObserver.cancel()
		}

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(selector.nearbyPeers.map { $0.isOwnAccountDevice }, [false, false])

		authProvider.updateSession(
			.signedIn(AuthenticatedAccount(uid: "uid-felix", email: "felix@example.com"))
		)
		try await registry.registerOrUpdateCurrentDevice(otherDevice)
		await coordinator.syncCurrentDeviceIfSignedIn()
		try await waitUntilCondition {
			selector.nearbyPeers.map { $0.isOwnAccountDevice } == [true, false]
				&& receiveViewModel.nearbyPeers.map { $0.isOwnAccountDevice } == [true, false]
		}

		XCTAssertEqual(
			coordinator.currentOwnDeviceIds(),
			Set(["USER_THIS_IPHONE", "USER_OTHER_MAC"])
		)
		XCTAssertEqual(selector.nearbyPeers.map { $0.isOwnAccountDevice }, [true, false])
		XCTAssertEqual(receiveViewModel.nearbyPeers.map { $0.isOwnAccountDevice }, [true, false])

		try await bridge.updateLocalDeviceName("Felix's iPhone 18 Pro Max")
		await coordinator.syncCurrentDeviceIfSignedIn()
		let syncedDevices = try await registry.fetchAccountDevices()
		let selfRecord = syncedDevices.first { $0.userNameId == "USER_THIS_IPHONE" }
		XCTAssertEqual(selfRecord?.deviceName, "Felix's iPhone 18 Pro Max")
		XCTAssertEqual(selfRecord?.displayAlias, "FelixCloud")
		XCTAssertEqual(selfRecord?.avatarEmoji, "🚀")

		let directorySelf = try await registry.lookupPeer(userNameId: "USER_THIS_IPHONE")
		XCTAssertEqual(directorySelf?.avatarEmoji, "🚀")
		XCTAssertEqual(directorySelf?.displayAlias, "FelixCloud")

		await coordinator.unregisterCurrentDeviceAndClear()
		try await waitUntilCondition {
			selector.nearbyPeers.map { $0.isOwnAccountDevice } == [false, false]
		}
		XCTAssertTrue(coordinator.currentOwnDeviceIds().isEmpty)
		XCTAssertEqual(selector.nearbyPeers.map { $0.isOwnAccountDevice }, [false, false])
	}

	private func waitUntilCondition(
		timeout: Duration = .seconds(1),
		condition: () -> Bool
	) async throws {
		let deadline = ContinuousClock.now + timeout
		while ContinuousClock.now < deadline {
			if condition() {
				return
			}
			try await Task.sleep(for: .milliseconds(10))
		}
	}

	func testTrustListManualAddUsesPeerDirectoryMetadataWhenAvailable() async throws {
		let authProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(
				AuthenticatedAccount(uid: "uid-alice", email: "alice@example.com")
			)
		)
		let registry = InMemoryDeviceRegistry(authSessionProvider: authProvider)
		try await registry.registerOrUpdateCurrentDevice(
			RegisteredDeviceRecord(
				userNameId: "USER_DIR_BOB",
				deviceName: "Bob's iPhone 17 Pro",
				displayAlias: "Bob",
				avatarEmoji: "🦊",
				fingerprintHex: String(repeating: "f", count: 64),
				publicKeyBase64: "pk_bob",
				ownerUid: "uid-bob"
			)
		)

		let bridge = MockCoreBridge()
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			peerDirectoryLookup: registry
		)
		viewModel.newUserIdInput = "user_dir_bob"
		await viewModel.submitNewUser()

		let addedPeer = try XCTUnwrap(viewModel.peers.first { $0.id == "USER_DIR_BOB" })
		XCTAssertEqual(addedPeer.displayAlias, "Bob")
		XCTAssertEqual(addedPeer.deviceName, "Bob's iPhone 17 Pro")
		XCTAssertEqual(addedPeer.avatarEmoji, "🦊")
		XCTAssertEqual(addedPeer.fingerprintHex, String(repeating: "f", count: 64))
		XCTAssertTrue(addedPeer.isTrusted)
	}

	func testTrustListManualAddSurfacesDirectoryLookupErrorsWithoutAddingPlaceholder() async throws {
		let authProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(
				AuthenticatedAccount(uid: "uid-alice", email: "alice@example.com")
			)
		)
		let registry = InMemoryDeviceRegistry(authSessionProvider: authProvider)
		registry.setSimulatedError(DeviceRegistryError.lookupFailed("network offline"))

		let bridge = MockCoreBridge()
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			peerDirectoryLookup: registry
		)
		viewModel.newUserIdInput = "USER_DIR_BOB"
		await viewModel.submitNewUser()

		XCTAssertTrue(viewModel.peers.isEmpty)
		XCTAssertEqual(
			viewModel.errorMessage,
			DeviceRegistryError.lookupFailed("network offline").errorDescription
		)
	}

	func testTrustListRefreshUpdatesSavedPeerProfileFromDirectoryWhileOfflineFromLan() async throws {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let registry = InMemoryDeviceRegistry(authSessionProvider: authProvider)

		let bobAccount = AuthenticatedAccount(uid: "uid-bob", email: "bob@example.com")
		authProvider.updateSession(.signedIn(bobAccount))
		try await registry.registerOrUpdateCurrentDevice(
			RegisteredDeviceRecord(
				userNameId: "USER_DIR_BOB",
				deviceName: "Bob's iPhone 17",
				displayAlias: "Bob",
				avatarEmoji: "😊",
				fingerprintHex: String(repeating: "a", count: 64),
				publicKeyBase64: "pk_bob",
				ownerUid: "uid-bob"
			)
		)

		let aliceAccount = AuthenticatedAccount(uid: "uid-alice", email: "alice@example.com")
		authProvider.updateSession(.signedIn(aliceAccount))
		let bridge = MockCoreBridge(localUserNameId: "USER_ALICE")
		let contactsStore = InMemoryTrustedContactsStore()
		let contactsCoordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authProvider,
			trustedContactsStore: contactsStore
		)
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			peerDirectoryLookup: registry,
			trustedContactsCoordinator: contactsCoordinator
		)

		viewModel.newUserIdInput = "USER_DIR_BOB"
		await viewModel.submitNewUser()
		XCTAssertEqual(viewModel.peers.first?.displayAlias, "Bob")
		XCTAssertEqual(viewModel.peers.first?.avatarEmoji, "😊")

		authProvider.updateSession(.signedIn(bobAccount))
		try await registry.registerOrUpdateCurrentDevice(
			RegisteredDeviceRecord(
				userNameId: "USER_DIR_BOB",
				deviceName: "Bob's iPhone 18 Pro",
				displayAlias: "Bob Updated",
				avatarEmoji: "🚀",
				fingerprintHex: String(repeating: "b", count: 64),
				publicKeyBase64: "pk_bob_2",
				ownerUid: "uid-bob"
			)
		)

		authProvider.updateSession(.signedIn(aliceAccount))
		await viewModel.refreshPeers()

		let refreshedPeer = try XCTUnwrap(viewModel.peers.first { $0.id == "USER_DIR_BOB" })
		XCTAssertEqual(refreshedPeer.displayAlias, "Bob Updated")
		XCTAssertEqual(refreshedPeer.avatarEmoji, "🚀")
		XCTAssertEqual(refreshedPeer.deviceName, "Bob's iPhone 18 Pro")
		XCTAssertEqual(refreshedPeer.fingerprintHex, String(repeating: "b", count: 64))

		let syncedContact = try XCTUnwrap(contactsStore.currentContacts(uid: "uid-alice").first)
		XCTAssertEqual(syncedContact.displayAlias, "Bob Updated")
		XCTAssertEqual(syncedContact.avatarEmoji, "🚀")
		XCTAssertEqual(syncedContact.deviceName, "Bob's iPhone 18 Pro")
		XCTAssertEqual(syncedContact.linkedUid, "uid-bob")
	}

	func testSettingsSignOutAndDeleteInvokeDeviceRegistryCleanupWhileAuthenticated() async throws {
		let account = AuthenticatedAccount(uid: "uid-felix", email: "felix@example.com")
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(
					email: "felix@example.com",
					password: "Password1!",
					account: account
				)
			],
			initialSession: .signedIn(account)
		)
		let accountStore = StubDeviceTestAccountStore()
		let registry = InMemoryDeviceRegistry(authSessionProvider: authService)
		let bridge = MockCoreBridge(
			localUserNameId: "USER_FELIX_DEV",
			localDisplayAlias: "Felix",
			localDeviceName: "iPhone 18 Pro"
		)
		let coordinator = AccountDeviceRegistryCoordinator(
			identityPort: bridge,
			authSessionProvider: authService,
			accountReader: accountStore,
			deviceRegistry: registry
		)
		await coordinator.syncCurrentDeviceIfSignedIn()
		let initialDevices = try await registry.fetchAccountDevices()
		XCTAssertEqual(initialDevices.count, 1)

		let settingsViewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: accountStore,
			authSessionProvider: authService,
			authService: authService,
			deviceSessionManager: coordinator
		)

		await settingsViewModel.loadUserProfile()
		settingsViewModel.userSettingsViewModel.deviceNameDraft = "Felix's Phone"
		await settingsViewModel.userSettingsViewModel.saveDeviceName()
		let syncedDevices = try await registry.fetchAccountDevices()
		XCTAssertEqual(syncedDevices.first?.deviceName, "Felix's Phone")

		await settingsViewModel.userSettingsViewModel.signOut()
		XCTAssertFalse(authService.currentSession().isAuthenticated)
		_ = try await authService.signIn(email: "felix@example.com", password: "Password1!")
		let afterSignOutDevices = try await registry.fetchAccountDevices()
		XCTAssertTrue(afterSignOutDevices.isEmpty)

		await coordinator.syncCurrentDeviceIfSignedIn()
		let resyncedDevices = try await registry.fetchAccountDevices()
		XCTAssertEqual(resyncedDevices.count, 1)
		await settingsViewModel.userSettingsViewModel.deleteAccount(
			reauthenticationPassword: "Password1!"
		)
		XCTAssertTrue(settingsViewModel.userSettingsViewModel.didDeleteAccount)
		XCTAssertFalse(authService.currentSession().isAuthenticated)
	}
}
