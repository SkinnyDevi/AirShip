import Foundation
import XCTest

@testable import AirShipKit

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
			coreBridge: bridge,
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
		XCTAssertEqual(viewModel.accountStatusSubtitle, SettingsAccountDisplayDefaults.guestModeSubtitle)

		await viewModel.loadUserProfile()
		XCTAssertEqual(viewModel.displayUsername, "GuestPhone")
		XCTAssertEqual(viewModel.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)

		viewModel.appearanceViewModel.selectMode(.dark)
		XCTAssertEqual(viewModel.selectedAppearanceMode, .dark)
	}

	func testSettingsRootSessionTransitionUpdatesSubtitleAndPreservesLocalAliasOnSignOut() async throws {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let viewModel = makeSettingsViewModel(authProvider: authProvider)
		let observerTask = Task { await viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(viewModel.accountStatusSubtitle, SettingsAccountDisplayDefaults.guestModeSubtitle)

		let signedInAccount = AuthenticatedAccount(
			uid: "uid-1",
			email: "alice@example.com",
			displayName: "Alice"
		)
		authProvider.updateSession(.signedIn(signedInAccount))
		try await Task.sleep(for: .milliseconds(30))

		XCTAssertTrue(viewModel.isAuthenticated)
		XCTAssertFalse(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(viewModel.accountStatusSubtitle, "alice@example.com")

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(30))

		XCTAssertFalse(viewModel.isAuthenticated)
		XCTAssertTrue(viewModel.showsGuestSignInPrompt)
		XCTAssertEqual(viewModel.accountStatusSubtitle, SettingsAccountDisplayDefaults.guestModeSubtitle)
		XCTAssertEqual(viewModel.displayUsername, "GuestPhone")
		XCTAssertEqual(viewModel.deviceAlias, "GuestPhone")
	}
}
