import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

private struct FailingUserAccountReader: UserAccountReading {
	func fetchCurrentProfile() async throws -> UserAccountProfile {
		throw UserAccountStorageError.persistenceFailed("Offline")
	}
}

@MainActor
final class ReceiveDeviceIdentityTests: XCTestCase {
	private func makeIsolatedStore(
		prefix: String,
		defaultUsernameProvider: @escaping @Sendable () -> String
	) -> LocalUserAccountStore {
		let suiteName = "\(prefix).\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}

		return LocalUserAccountStore(
			suiteName: suiteName,
			defaultUsernameProvider: defaultUsernameProvider
		)
	}

	func testFormattedLocalDeviceStatusLabelMatchesRequiredCopy() {
		XCTAssertEqual(
			formattedLocalDeviceStatusLabel(username: "FelixPhone"),
			"Your device: FelixPhone"
		)
	}

	func testReceiveViewModelTracksLocalAndCloudUsernameAcrossAuthTransitions() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "DefaultDevice")
		let localStore = makeIsolatedStore(prefix: "airship.test.receive.local") {
			bridge.getLocalDisplayAlias()
		}
		let cloudStore = makeIsolatedStore(prefix: "airship.test.receive.cloud") {
			"CloudFallback"
		}
		_ = try await localStore.updateUsername("LocalFelix")
		_ = try await cloudStore.updateUsername("CloudFelix")

		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			accountReader: sessionStore
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		let initialDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < initialDeadline, receiveViewModel.localDisplayAlias != "LocalFelix" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "LocalFelix")

		let account = AuthenticatedAccount(
			uid: "uid-felix",
			email: "felix@example.com",
			displayName: "AuthDisplayName"
		)
		authProvider.updateSession(.signedIn(account))
		let cloudDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < cloudDeadline, receiveViewModel.localDisplayAlias != "CloudFelix" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "CloudFelix")

		authProvider.updateSession(.signedOut)
		let signOutDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < signOutDeadline, receiveViewModel.localDisplayAlias != "LocalFelix" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "LocalFelix")
	}

	func testReceiveViewModelFallsBackToAccountDisplayNameWhenProfileFetchFails() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "FallbackDevice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			accountReader: FailingUserAccountReader()
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(60))
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "FallbackDevice")

		let account = AuthenticatedAccount(
			uid: "uid-offline",
			email: "offline@example.com",
			displayName: "OfflineCloudUser"
		)
		authProvider.updateSession(.signedIn(account))
		let deadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < deadline, receiveViewModel.localDisplayAlias != "OfflineCloudUser" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "OfflineCloudUser")
	}

	func testReceiveViewModelSyncsCloudUsernameToCoreBridgeOnSignInAndPreservesOnSignOut()
		async throws
	{
		let bridge = MockCoreBridge(localDisplayAlias: "iPhone 18 Pro Max")
		let localStore = makeIsolatedStore(prefix: "airship.test.receive.sync.local") {
			bridge.getLocalDisplayAlias()
		}
		let cloudStore = makeIsolatedStore(prefix: "airship.test.receive.sync.cloud") {
			"SimUsername"
		}
		_ = try await cloudStore.updateUsername("SimUsername")

		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			accountReader: sessionStore
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(60))
		XCTAssertEqual(bridge.getLocalDisplayAlias(), "iPhone 18 Pro Max")

		let account = AuthenticatedAccount(
			uid: "uid-sim",
			email: "sim@example.com",
			displayName: "SimUsername"
		)
		authProvider.updateSession(.signedIn(account))
		let simDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < simDeadline,
			receiveViewModel.localDisplayAlias != "SimUsername"
				|| bridge.getLocalDisplayAlias() != "SimUsername"
		{
			try await Task.sleep(for: .milliseconds(10))
		}

		XCTAssertEqual(receiveViewModel.localDisplayAlias, "SimUsername")
		XCTAssertEqual(bridge.getLocalDisplayAlias(), "SimUsername")

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(60))

		XCTAssertEqual(receiveViewModel.localDisplayAlias, "SimUsername")
		XCTAssertEqual(bridge.getLocalDisplayAlias(), "SimUsername")
	}

	func testReceiveViewModelSyncsBridgeAliasBackToStoredGuestAliasOnSignOut() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "iPhone 18 Pro Max")
		let localStore = makeIsolatedStore(prefix: "airship.test.receive.guest.local") {
			bridge.getLocalDisplayAlias()
		}
		let cloudStore = makeIsolatedStore(prefix: "airship.test.receive.guest.cloud") {
			"Lolmao18"
		}
		_ = try await localStore.updateUsername("iPhone 18 Pro Max")
		_ = try await cloudStore.updateUsername("Lolmao18")

		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			accountReader: sessionStore
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		let account = AuthenticatedAccount(
			uid: "uid-lolmao",
			email: "lolmao@example.com",
			displayName: "Lolmao18"
		)
		authProvider.updateSession(.signedIn(account))
		let signInDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < signInDeadline,
			receiveViewModel.localDisplayAlias != "Lolmao18"
				|| bridge.getLocalDisplayAlias() != "Lolmao18"
		{
			try await Task.sleep(for: .milliseconds(10))
		}

		XCTAssertEqual(receiveViewModel.localDisplayAlias, "Lolmao18")
		XCTAssertEqual(bridge.getLocalDisplayAlias(), "Lolmao18")

		authProvider.updateSession(.signedOut)
		let guestDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < guestDeadline,
			receiveViewModel.localDisplayAlias != "iPhone 18 Pro Max"
				|| bridge.getLocalDisplayAlias() != "iPhone 18 Pro Max"
		{
			try await Task.sleep(for: .milliseconds(10))
		}

		XCTAssertEqual(receiveViewModel.localDisplayAlias, "iPhone 18 Pro Max")
		XCTAssertEqual(bridge.getLocalDisplayAlias(), "iPhone 18 Pro Max")
	}

	func testReceiveViewModelSyncsLocalAndCloudAvatarEmojiToCoreBridge() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "GuestDevice")
		let localStore = makeIsolatedStore(prefix: "airship.test.receive.emoji.local") {
			bridge.getLocalDisplayAlias()
		}
		let cloudStore = makeIsolatedStore(prefix: "airship.test.receive.emoji.cloud") {
			"CloudUser"
		}
		_ = try await localStore.updateAvatarEmoji("🐱")
		_ = try await cloudStore.updateAvatarEmoji("🚀")

		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			accountReader: sessionStore
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		let catDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < catDeadline, bridge.getLocalAvatarEmoji() != "🐱" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(bridge.getLocalAvatarEmoji(), "🐱")

		let account = AuthenticatedAccount(
			uid: "uid-emoji",
			email: "emoji@example.com",
			displayName: "CloudUser"
		)
		authProvider.updateSession(.signedIn(account))
		let rocketDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < rocketDeadline, bridge.getLocalAvatarEmoji() != "🚀" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(bridge.getLocalAvatarEmoji(), "🚀")

		authProvider.updateSession(.signedOut)
		let revertDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < revertDeadline, bridge.getLocalAvatarEmoji() != "🐱" {
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(bridge.getLocalAvatarEmoji(), "🐱")
	}
}
