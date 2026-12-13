import AirShipTestSupport
import SwiftUI
import XCTest

@testable import AirShipCoreBridge
@testable import AirShipDesignSystem
@testable import AirShipDomain
@testable import FeatureAuth
@testable import FeatureSettings
@testable import FeatureTrustList

// -----------------------------------------------------------------------------
// 1. Auth Sheet Presentation & Tab Trigger Integration Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

@MainActor
final class AuthSheetPresentationTests: XCTestCase {
	private func makeIsolatedSuiteName(prefix: String) -> String {
		let suiteName = "\(prefix).\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		return suiteName
	}

	func testPresentAndDismissResetAuthViewModelState() async {
		let service = InMemoryAuthService()
		let coordinator = AuthSheetCoordinator(authService: service)

		XCTAssertFalse(coordinator.isPresented)

		coordinator.present(initialMode: .signIn)
		XCTAssertTrue(coordinator.isPresented)
		XCTAssertEqual(coordinator.authViewModel.mode, .signIn)

		coordinator.authViewModel.emailInput = "bad"
		await coordinator.authViewModel.submit()
		XCTAssertNotNil(coordinator.authViewModel.errorMessage)

		coordinator.dismiss()
		XCTAssertFalse(coordinator.isPresented)

		coordinator.present(initialMode: .createAccount)
		XCTAssertTrue(coordinator.isPresented)
		XCTAssertEqual(coordinator.authViewModel.mode, .createAccount)
		XCTAssertTrue(coordinator.authViewModel.emailInput.isEmpty)
		XCTAssertNil(coordinator.authViewModel.errorMessage)
	}

	func testTab2AndTab3TriggersPresentSheetAndUnlockBothTabsOnAuthentication() async throws {
		let samplePeer = PeerBridgeModel(
			id: "USER_PEER_1",
			displayAlias: "Alice Phone",
			fingerprintHex: String(repeating: "1", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(initialPeers: [samplePeer])
		let authService = InMemoryAuthService(initialSession: .signedOut)
		let accountStore = LocalUserAccountStore(
			suiteName: makeIsolatedSuiteName(prefix: "airship.test.account")
		) {
			bridge.getLocalDisplayAlias()
		}
		let appearanceStore = LocalAppearancePreferencesStore(
			suiteName: makeIsolatedSuiteName(prefix: "airship.test.appearance")
		)

		let trustViewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authService
		)
		let settingsViewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: accountStore,
			appearanceStore: appearanceStore,
			authSessionProvider: authService
		)
		let coordinator = AuthSheetCoordinator(authService: authService)

		let trustObserver = Task { await trustViewModel.startObservingAuthSession() }
		let settingsObserver = Task { await settingsViewModel.startObservingAuthSession() }
		let userSettingsObserver = Task {
			await settingsViewModel.userSettingsViewModel.startObservingAuthSession()
		}
		defer {
			trustObserver.cancel()
			settingsObserver.cancel()
			userSettingsObserver.cancel()
		}

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertFalse(trustViewModel.isAuthenticated)
		XCTAssertTrue(settingsViewModel.showsGuestSignInPrompt)
		XCTAssertFalse(settingsViewModel.userSettingsViewModel.showsCloudAccountControls)

		coordinator.present(initialMode: .createAccount)
		XCTAssertTrue(coordinator.isPresented)

		coordinator.authViewModel.usernameInput = "Alice"
		coordinator.authViewModel.emailInput = "alice@example.com"
		coordinator.authViewModel.passwordInput = "Secret123!"
		coordinator.authViewModel.confirmPasswordInput = "Secret123!"
		await coordinator.authViewModel.submit()

		try await Task.sleep(for: .milliseconds(30))

		XCTAssertFalse(coordinator.isPresented)
		XCTAssertTrue(trustViewModel.isAuthenticated)
		XCTAssertEqual(trustViewModel.peers.count, 1)
		XCTAssertTrue(settingsViewModel.isAuthenticated)
		XCTAssertFalse(settingsViewModel.showsGuestSignInPrompt)
		XCTAssertEqual(settingsViewModel.accountStatusSubtitle, "alice@example.com")
		XCTAssertTrue(settingsViewModel.userSettingsViewModel.isAuthenticated)
		XCTAssertTrue(settingsViewModel.userSettingsViewModel.showsCloudAccountControls)
	}

	func testAuthFlowSheetViewInstantiatesForSignInAndCreateAccountModes() {
		let service = InMemoryAuthService()
		let signInViewModel = AuthViewModel(authService: service, initialMode: .signIn)
		let createViewModel = AuthViewModel(authService: service, initialMode: .createAccount)

		let signInSheet = AuthFlowSheetView(viewModel: signInViewModel)
		let createSheet = AuthFlowSheetView(viewModel: createViewModel) {}
		let forgotSheet = ForgotPasswordSheet(
			viewModel: signInViewModel.makeForgotPasswordViewModel()
		) {}

		XCTAssertEqual(signInSheet.viewModel.mode, .signIn)
		XCTAssertEqual(createSheet.viewModel.mode, .createAccount)
		XCTAssertTrue(forgotSheet.viewModel.emailInput.isEmpty)

		let bridge = MockCoreBridge()
		let trustView = TrustListView(
			viewModel: TrustListViewModel(
				identityPort: bridge,
				peerDirectoryPort: bridge,
				networkTransportPort: bridge,
				authSessionProvider: service
			),
			onRequestSignIn: {}
		)
		let settingsView = SettingsView(
			viewModel: SettingsViewModel(
				identityPort: bridge,
				networkTransportPort: bridge,
				peerDirectoryPort: bridge,
				authSessionProvider: service
			),
			onRequestSignIn: {}
		)
		let userSettingsView = UserSettingsView(
			viewModel: settingsView.viewModel.userSettingsViewModel,
			onRequestSignIn: {}
		)
		XCTAssertFalse(trustView.viewModel.isAuthenticated)
		XCTAssertTrue(settingsView.viewModel.showsGuestSignInPrompt)
		XCTAssertFalse(userSettingsView.viewModel.showsCloudAccountControls)
	}

	func testFeedbackCardUsesGlobalTwoSecondAutoDismissDelay() {
		XCTAssertEqual(AirShipTheme.feedbackCardAutoDismissDelay, .seconds(2))

		let card = AirShipFeedbackCard(message: "Test", color: .red)
		XCTAssertEqual(card.autoDismissDelay, AirShipTheme.feedbackCardAutoDismissDelay)
	}
}
