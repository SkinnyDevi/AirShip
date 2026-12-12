import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. SessionAwareUserAccountStore Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

final class SessionAwareUserAccountStoreTests: XCTestCase {
	private func makeIsolatedStore(
		prefix: String,
		defaultUsername: String
	) -> LocalUserAccountStore {
		let suiteName = "\(prefix).\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		return LocalUserAccountStore(suiteName: suiteName) {
			defaultUsername
		}
	}

	func testRoutesReadsAndWritesBySessionAndMirrorsAliasForSignOut() async throws {
		let localStore = makeIsolatedStore(
			prefix: "airship.test.local", defaultUsername: "LocalDefault")
		let cloudStore = makeIsolatedStore(
			prefix: "airship.test.cloud", defaultUsername: "CloudDefault")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)

		_ = try await sessionStore.updateUsername("LocalAlias")
		_ = try await sessionStore.updateAvatarEmoji("🦊")

		let cloudWhileSignedOut = try await cloudStore.fetchCurrentProfile()
		XCTAssertEqual(cloudWhileSignedOut.username, "CloudDefault")
		XCTAssertEqual(cloudWhileSignedOut.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)

		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		authProvider.updateSession(.signedIn(account))

		_ = try await sessionStore.updateUsername("CloudAlias")
		_ = try await sessionStore.updateAvatarEmoji("🚀")

		let cloudProfile = try await cloudStore.fetchCurrentProfile()
		let mirroredLocalProfile = try await localStore.fetchCurrentProfile()
		XCTAssertEqual(cloudProfile.username, "CloudAlias")
		XCTAssertEqual(cloudProfile.avatarEmoji, "🚀")
		XCTAssertEqual(mirroredLocalProfile.username, "CloudAlias")
		XCTAssertEqual(mirroredLocalProfile.avatarEmoji, "🚀")

		authProvider.updateSession(.signedOut)
		let profileAfterSignOut = try await sessionStore.fetchCurrentProfile()
		XCTAssertEqual(profileAfterSignOut.username, "CloudAlias")
		XCTAssertEqual(profileAfterSignOut.avatarEmoji, "🚀")
	}

	func testDeleteAccountWhileSignedInClearsBothCloudAndLocalStores() async throws {
		let localStore = makeIsolatedStore(
			prefix: "airship.test.local", defaultUsername: "LocalDefault")
		let cloudStore = makeIsolatedStore(
			prefix: "airship.test.cloud", defaultUsername: "CloudDefault")
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)

		_ = try await sessionStore.updateUsername("AliceCustom")
		_ = try await sessionStore.updateAvatarEmoji("🚀")
		try await sessionStore.deleteAccount()

		let localAfterDelete = try await localStore.fetchCurrentProfile()
		let cloudAfterDelete = try await cloudStore.fetchCurrentProfile()
		XCTAssertEqual(localAfterDelete.username, "LocalDefault")
		XCTAssertEqual(localAfterDelete.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
		XCTAssertEqual(cloudAfterDelete.username, "CloudDefault")
		XCTAssertEqual(cloudAfterDelete.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
	}
}

// -----------------------------------------------------------------------------
// 2. Signed-In UserSettingsViewModel Flow Tests
// -----------------------------------------------------------------------------

@MainActor
final class UserSettingsSignedInFlowsTests: XCTestCase {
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

	private func makeSystemUnderTest() -> (
		viewModel: UserSettingsViewModel,
		bridge: MockCoreBridge,
		authService: InMemoryAuthService
	) {
		let bridge = MockCoreBridge(localDisplayAlias: "AlicePhone")
		let localStore = makeIsolatedStore(prefix: "airship.test.local") {
			bridge.getLocalDisplayAlias()
		}
		let cloudStore = makeIsolatedStore(prefix: "airship.test.cloud") {
			bridge.getLocalDisplayAlias()
		}
		let account = AuthenticatedAccount(
			uid: "uid-alice",
			email: "alice@example.com",
			displayName: "Alice"
		)
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "secret123", account: account)
			],
			initialSession: .signedIn(account)
		)
		authService.setRequiresRecentLoginOnDelete(true)

		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authService
		)
		let viewModel = UserSettingsViewModel(
			accountStore: sessionStore,
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authService,
			authService: authService
		)
		return (viewModel, bridge, authService)
	}

	func testSendPasswordResetSendsForActiveSignedInEmailAndBlocksWhenSignedOut() async throws {
		let context = makeSystemUnderTest()
		let observerTask = Task { await context.viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		await context.viewModel.sendPasswordReset()
		XCTAssertEqual(context.authService.recordedPasswordResetEmails(), ["alice@example.com"])
		XCTAssertEqual(
			context.viewModel.statusMessage,
			UserSettingsDisplayCopy.passwordResetSentMessage
		)
		XCTAssertNil(context.viewModel.errorMessage)

		try await context.authService.signOut()
		let signOutDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < signOutDeadline, context.viewModel.isAuthenticated {
			try await Task.sleep(for: .milliseconds(10))
		}

		await context.viewModel.sendPasswordReset()
		XCTAssertEqual(
			context.viewModel.errorMessage,
			AuthError.authenticationRequired.errorDescription
		)
		XCTAssertEqual(context.authService.recordedPasswordResetEmails(), ["alice@example.com"])
	}

	func testSignOutEndsSessionAndPreservesLocalDeviceAlias() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		context.viewModel.usernameDraft = "AliceMacBook"
		await context.viewModel.saveUsername()
		XCTAssertEqual(context.bridge.getLocalDisplayAlias(), "AliceMacBook")

		await context.viewModel.signOut()

		XCTAssertEqual(context.authService.currentSession(), .signedOut)
		XCTAssertEqual(context.bridge.getLocalDisplayAlias(), "AliceMacBook")
		XCTAssertEqual(context.viewModel.statusMessage, UserSettingsDisplayCopy.signedOutMessage)
		XCTAssertNil(context.viewModel.errorMessage)
	}

	func testDeleteAccountRequiresValidReauthenticationPasswordBeforeDeleting() async {
		let context = makeSystemUnderTest()
		let initialUserNameId = context.bridge.getLocalUserNameId()
		await context.viewModel.loadProfile()

		context.viewModel.deleteReauthPasswordDraft = ""
		await context.viewModel.confirmDeleteAccount()
		XCTAssertEqual(context.viewModel.errorMessage, AuthError.emptyPassword.errorDescription)
		XCTAssertFalse(context.viewModel.didDeleteAccount)
		XCTAssertTrue(context.authService.recordedDeletedUids().isEmpty)
		XCTAssertEqual(context.bridge.getLocalUserNameId(), initialUserNameId)

		context.viewModel.deleteReauthPasswordDraft = "wrong"
		await context.viewModel.confirmDeleteAccount()
		XCTAssertEqual(context.viewModel.errorMessage, AuthError.invalidCredentials.errorDescription)
		XCTAssertFalse(context.viewModel.didDeleteAccount)
		XCTAssertTrue(context.authService.recordedDeletedUids().isEmpty)
		XCTAssertEqual(context.bridge.getLocalUserNameId(), initialUserNameId)

		context.viewModel.deleteReauthPasswordDraft = "secret123"
		await context.viewModel.confirmDeleteAccount()

		XCTAssertTrue(context.viewModel.didDeleteAccount)
		XCTAssertEqual(context.authService.recordedDeletedUids(), ["uid-alice"])
		XCTAssertEqual(context.authService.currentSession(), .signedOut)
		XCTAssertEqual(context.bridge.getLocalUserNameId(), "USER_RESET")
		XCTAssertTrue(context.viewModel.deleteReauthPasswordDraft.isEmpty)
		XCTAssertEqual(
			context.viewModel.statusMessage,
			UserSettingsDisplayCopy.cloudAccountDeletedMessage
		)
	}

	func testConfirmPasswordChangeValidatesPolicyConfirmationAndCurrentPassword() async throws {
		let context = makeSystemUnderTest()

		context.viewModel.currentPasswordDraft = ""
		context.viewModel.newPasswordDraft = "NewPass1!"
		context.viewModel.confirmNewPasswordDraft = "NewPass1!"
		await context.viewModel.confirmPasswordChange()
		XCTAssertEqual(context.viewModel.errorMessage, AuthError.emptyPassword.errorDescription)
		XCTAssertFalse(context.viewModel.didChangePassword)

		context.viewModel.currentPasswordDraft = "secret123"
		context.viewModel.newPasswordDraft = "nouppercase1!"
		context.viewModel.confirmNewPasswordDraft = "nouppercase1!"
		await context.viewModel.confirmPasswordChange()
		XCTAssertEqual(
			context.viewModel.errorMessage, AuthError.passwordMissingUppercase.errorDescription)
		XCTAssertFalse(context.viewModel.didChangePassword)

		context.viewModel.newPasswordDraft = "NewPass1!"
		context.viewModel.confirmNewPasswordDraft = "Different1!"
		await context.viewModel.confirmPasswordChange()
		XCTAssertEqual(
			context.viewModel.errorMessage, AuthError.passwordsDoNotMatch.errorDescription)
		XCTAssertFalse(context.viewModel.didChangePassword)

		context.viewModel.currentPasswordDraft = "wrong"
		context.viewModel.confirmNewPasswordDraft = "NewPass1!"
		await context.viewModel.confirmPasswordChange()
		XCTAssertEqual(
			context.viewModel.errorMessage, AuthError.invalidCredentials.errorDescription)
		XCTAssertFalse(context.viewModel.didChangePassword)

		context.viewModel.currentPasswordDraft = "secret123"
		await context.viewModel.confirmPasswordChange()
		XCTAssertTrue(context.viewModel.didChangePassword)
		XCTAssertNil(context.viewModel.errorMessage)
		XCTAssertEqual(
			context.viewModel.statusMessage, UserSettingsDisplayCopy.passwordUpdatedMessage)
		XCTAssertTrue(context.viewModel.currentPasswordDraft.isEmpty)
		XCTAssertTrue(context.viewModel.newPasswordDraft.isEmpty)
		XCTAssertTrue(context.viewModel.confirmNewPasswordDraft.isEmpty)

		try await context.authService.signOut()
		let account = try await context.authService.signIn(
			email: "alice@example.com", password: "NewPass1!")
		XCTAssertEqual(account.uid, "uid-alice")
	}

	func testConfirmPasswordChangeBlocksWhenSignedOutAndPrepareResetsState() async throws {
		let context = makeSystemUnderTest()
		let observerTask = Task { await context.viewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		context.viewModel.currentPasswordDraft = "secret123"
		context.viewModel.newPasswordDraft = "NewPass1!"
		context.viewModel.confirmNewPasswordDraft = "NewPass1!"
		await context.viewModel.confirmPasswordChange()
		XCTAssertTrue(context.viewModel.didChangePassword)

		context.viewModel.currentPasswordDraft = "stale"
		context.viewModel.preparePasswordResetSheet()
		XCTAssertFalse(context.viewModel.didChangePassword)
		XCTAssertTrue(context.viewModel.currentPasswordDraft.isEmpty)
		XCTAssertNil(context.viewModel.statusMessage)
		XCTAssertNil(context.viewModel.errorMessage)

		try await context.authService.signOut()
		let signOutDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < signOutDeadline, context.viewModel.isAuthenticated {
			try await Task.sleep(for: .milliseconds(10))
		}
		await context.viewModel.confirmPasswordChange()
		XCTAssertEqual(
			context.viewModel.errorMessage, AuthError.authenticationRequired.errorDescription)
	}

	func testSendPasswordResetChecksEmailDomainBeforeCallingResetService() async {
		struct RejectingDomainValidator: EmailDomainValidating {
			func ensureDomainCanReceiveEmail(for normalizedEmail: String) async throws {
				throw AuthError.emailDomainNotFound
			}
		}

		let account = AuthenticatedAccount(
			uid: "uid-alice",
			email: "alice@fake-domain.invalid",
			displayName: "Alice"
		)
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(
					email: "alice@fake-domain.invalid",
					password: "secret123",
					account: account
				)
			],
			initialSession: .signedIn(account)
		)
		let bridge = MockCoreBridge()
		let viewModel = UserSettingsViewModel(
			accountStore: makeIsolatedStore(prefix: "airship.test.mx") {
				bridge.getLocalDisplayAlias()
			},
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authService,
			authService: authService,
			emailDomainValidator: RejectingDomainValidator()
		)

		await viewModel.sendPasswordReset()

		XCTAssertEqual(viewModel.errorMessage, AuthError.emailDomainNotFound.errorDescription)
		XCTAssertNil(viewModel.statusMessage)
		XCTAssertTrue(authService.recordedPasswordResetEmails().isEmpty)
	}
}
