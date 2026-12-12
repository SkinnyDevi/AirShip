import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. User Settings Guest Mode Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

@MainActor
final class UserSettingsGuestModeTests: XCTestCase {
	private func makeIsolatedSuiteName() -> String {
		let suiteName = "airship.test.usersettings.\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		return suiteName
	}

	private func makeSystemUnderTest(
		localAlias: String = "GuestPhone",
		authProvider: InMemoryAuthSessionProvider
	) -> (
		viewModel: UserSettingsViewModel,
		bridge: MockCoreBridge
	) {
		let bridge = MockCoreBridge(localDisplayAlias: localAlias)
		let store = LocalUserAccountStore(suiteName: makeIsolatedSuiteName()) {
			bridge.getLocalDisplayAlias()
		}
		let viewModel = UserSettingsViewModel(
			accountStore: store,
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authProvider
		)
		return (viewModel, bridge)
	}

	func testGuestModeAllowsEditingLocalDeviceAliasAndAvatarEmoji() async {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let context = makeSystemUnderTest(authProvider: authProvider)

		XCTAssertFalse(context.viewModel.isAuthenticated)
		XCTAssertFalse(context.viewModel.showsCloudAccountControls)
		XCTAssertEqual(
			context.viewModel.aliasSectionTitle, UserSettingsDisplayCopy.guestAliasSectionTitle)
		XCTAssertEqual(
			context.viewModel.aliasSaveButtonTitle, UserSettingsDisplayCopy.guestAliasSaveButtonTitle)
		XCTAssertEqual(context.viewModel.accountModeFootnote, UserSettingsDisplayCopy.guestModeFootnote)

		await context.viewModel.loadProfile()
		context.viewModel.usernameDraft = "GuestMac"
		await context.viewModel.saveUsername()

		XCTAssertEqual(context.viewModel.profile.username, "GuestMac")
		XCTAssertEqual(context.bridge.getLocalDisplayAlias(), "GuestMac")
		XCTAssertNil(context.viewModel.errorMessage)
		XCTAssertEqual(context.viewModel.statusMessage, "Device alias updated")

		await context.viewModel.selectAvatarEmoji("🚀")
		XCTAssertEqual(context.viewModel.profile.avatarEmoji, "🚀")
		XCTAssertNil(context.viewModel.errorMessage)
	}

	func testGuestModeBlocksAccountDeletion() async {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let context = makeSystemUnderTest(authProvider: authProvider)
		let initialUserNameId = context.bridge.getLocalUserNameId()

		await context.viewModel.loadProfile()
		await context.viewModel.deleteAccount()

		XCTAssertFalse(context.viewModel.didDeleteAccount)
		XCTAssertNil(context.viewModel.statusMessage)
		XCTAssertEqual(
			context.viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)
		XCTAssertEqual(context.bridge.getLocalUserNameId(), initialUserNameId)
	}

	func testSessionTransitionUpdatesCloudControlsAndLabels() async throws {
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let context = makeSystemUnderTest(authProvider: authProvider)
		let observerTask = Task { await context.viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(60))
		XCTAssertFalse(context.viewModel.showsCloudAccountControls)
		XCTAssertEqual(
			context.viewModel.aliasSectionTitle, UserSettingsDisplayCopy.guestAliasSectionTitle)

		let signedInAccount = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		authProvider.updateSession(.signedIn(signedInAccount))
		let signInDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < signInDeadline, !context.viewModel.isAuthenticated {
			try await Task.sleep(for: .milliseconds(10))
		}

		XCTAssertTrue(context.viewModel.isAuthenticated)
		XCTAssertTrue(context.viewModel.showsCloudAccountControls)
		XCTAssertEqual(
			context.viewModel.aliasSectionTitle, UserSettingsDisplayCopy.signedInAliasSectionTitle)
		XCTAssertEqual(
			context.viewModel.aliasSaveButtonTitle, UserSettingsDisplayCopy.signedInAliasSaveButtonTitle)

		authProvider.updateSession(.signedOut)
		let signOutDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < signOutDeadline, context.viewModel.isAuthenticated {
			try await Task.sleep(for: .milliseconds(10))
		}

		XCTAssertFalse(context.viewModel.isAuthenticated)
		XCTAssertFalse(context.viewModel.showsCloudAccountControls)
		XCTAssertEqual(
			context.viewModel.aliasSectionTitle, UserSettingsDisplayCopy.guestAliasSectionTitle)
	}
}
