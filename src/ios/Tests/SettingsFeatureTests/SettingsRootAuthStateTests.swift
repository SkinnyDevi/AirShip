import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Settings Root Auth State Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

@MainActor
final class SettingsRootAuthStateTests: XCTestCase {
	private func makeIsolatedSuiteName(prefix: String) -> String {
		let suiteName = "\(prefix).\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		return suiteName
	}

	private func makeSettingsViewModel(
		localAlias: String = "GuestPhone",
		authProvider: InMemoryAuthSessionProvider
	) -> SettingsViewModel {
		let bridge = MockCoreBridge(localDisplayAlias: localAlias)
		let accountSuite = makeIsolatedSuiteName(prefix: "airship.test.account")
		let appearanceSuite = makeIsolatedSuiteName(prefix: "airship.test.appearance")
		let accountStore = LocalUserAccountStore(suiteName: accountSuite) {
			bridge.getLocalDisplayAlias()
		}
		let appearanceStore = LocalAppearancePreferencesStore(suiteName: appearanceSuite)

		return SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: accountStore,
			appearanceStore: appearanceStore,
			authSessionProvider: authProvider
		)
	}

	func testSettingsRootDefaultsToGuestModeWhenSignedOut() async {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let viewModel = makeSettingsViewModel(authProvider: authProvider)

		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(
			viewModel.accountStatusSubtitle, SettingsAccountDisplayDefaults.guestModeSubtitle)

		await viewModel.loadUserProfile()
		XCTAssertEqual(viewModel.displayUsername, "GuestPhone")
		XCTAssertEqual(viewModel.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)

		viewModel.appearanceViewModel.selectMode(.dark)
		XCTAssertEqual(viewModel.selectedAppearanceMode, .dark)
	}

	private func waitUntil(
		timeout: Duration = .seconds(1),
		condition: () -> Bool
	) async throws {
		let deadline = ContinuousClock.now + timeout
		while !condition() {
			if ContinuousClock.now >= deadline { return }
			try await Task.sleep(for: .milliseconds(10))
		}
	}

	func testSettingsRootSessionTransitionUpdatesSubtitleAndPreservesLocalAliasOnSignOut()
		async throws
	{
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let viewModel = makeSettingsViewModel(authProvider: authProvider)
		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(
			viewModel.accountStatusSubtitle, SettingsAccountDisplayDefaults.guestModeSubtitle)

		let signedInAccount = AuthenticatedAccount(
			uid: "uid-1",
			email: "alice@example.com",
			displayName: "Alice"
		)
		authProvider.updateSession(.signedIn(signedInAccount))
		try await waitUntil { viewModel.isAuthenticated }

		XCTAssertTrue(viewModel.isAuthenticated)
		XCTAssertFalse(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(viewModel.accountStatusSubtitle, "alice@example.com")

		authProvider.updateSession(.signedOut)
		try await waitUntil { !viewModel.isAuthenticated }

		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(
			viewModel.accountStatusSubtitle, SettingsAccountDisplayDefaults.guestModeSubtitle)
		XCTAssertEqual(viewModel.displayUsername, "GuestPhone")
		XCTAssertEqual(viewModel.deviceAlias, "GuestPhone")
	}

	func testSettingsRootReloadsCloudProfileWhenSessionTransitionsToSignedIn() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "GuestPhone")
		let localSuite = makeIsolatedSuiteName(prefix: "airship.test.local")
		let cloudSuite = makeIsolatedSuiteName(prefix: "airship.test.cloud")
		let appearanceSuite = makeIsolatedSuiteName(prefix: "airship.test.appearance")
		let localStore = LocalUserAccountStore(suiteName: localSuite) { "GuestPhone" }
		let cloudStore = LocalUserAccountStore(suiteName: cloudSuite) { "CloudAlice" }
		_ = try await localStore.updateUsername("GuestPhone")
		_ = try await cloudStore.updateUsername("CloudAlice")
		_ = try await cloudStore.updateAvatarEmoji("🚀")

		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)
		let viewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: sessionStore,
			appearanceStore: LocalAppearancePreferencesStore(suiteName: appearanceSuite),
			authSessionProvider: authProvider
		)

		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		XCTAssertEqual(viewModel.displayUsername, "GuestPhone")
		XCTAssertEqual(viewModel.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)

		let signedInAccount = AuthenticatedAccount(
			uid: "uid-1",
			email: "alice@example.com",
			displayName: "CloudAlice"
		)
		authProvider.updateSession(.signedIn(signedInAccount))
		try await waitUntil {
			viewModel.displayUsername == "CloudAlice" && bridge.getLocalAvatarEmoji() == "🚀"
		}

		XCTAssertEqual(viewModel.displayUsername, "CloudAlice")
		XCTAssertEqual(viewModel.avatarEmoji, "🚀")
		XCTAssertEqual(bridge.getLocalAvatarEmoji(), "🚀")
	}
}
