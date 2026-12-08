import XCTest

@testable import AirShipKit

// -----------------------------------------------------------------------------
// 1. Auth Validation & Domain Model Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

final class AuthValidationTests: XCTestCase {
	func testValidateAuthEmailNormalizesValidAndRejectsInvalid() {
		XCTAssertEqual(
			AuthValidation.validateAuthEmail("  Alice.Dev@Example.COM "),
			.success("alice.dev@example.com"))
		XCTAssertEqual(AuthValidation.validateAuthEmail(""), .failure(.emptyEmail))
		XCTAssertEqual(AuthValidation.validateAuthEmail("   "), .failure(.emptyEmail))
		XCTAssertEqual(
			AuthValidation.validateAuthEmail("missing-at.com"), .failure(.invalidEmailFormat))
		XCTAssertEqual(
			AuthValidation.validateAuthEmail("alice@localhost"), .failure(.invalidEmailFormat))
		XCTAssertEqual(
			AuthValidation.validateAuthEmail("alice@exam ple.com"), .failure(.invalidEmailFormat))
	}

	func testValidateAuthPasswordEnforcesLengthAndPreservesSpaces() {
		XCTAssertEqual(AuthValidation.validateAuthPassword(""), .failure(.emptyPassword))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("12345"), .failure(.weakPassword(minimumLength: 6)))
		XCTAssertEqual(AuthValidation.validateAuthPassword("123456"), .success("123456"))
		XCTAssertEqual(AuthValidation.validateAuthPassword("  123456  "), .success("  123456  "))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("abc", enforceMinimumLength: false), .success("abc"))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("", enforceMinimumLength: false), .failure(.emptyPassword)
		)
	}

	func testValidatePasswordConfirmationMatchesOrFails() {
		XCTAssertTrue(
			(try? AuthValidation.validatePasswordConfirmation(
				password: "secret123", confirmation: "secret123"
			).get())
				!= nil)
		let mismatchResult = AuthValidation.validatePasswordConfirmation(
			password: "secret123", confirmation: "secret124")
		if case .failure(let error) = mismatchResult {
			XCTAssertEqual(error, .passwordsDoNotMatch)
		} else {
			XCTFail("Expected .passwordsDoNotMatch error")
		}
	}

	func testValidateAuthUsernameChecksBoundsAndTrims() {
		XCTAssertEqual(AuthValidation.validateAuthUsername("  Alice  "), .success("Alice"))
		XCTAssertEqual(AuthValidation.validateAuthUsername(""), .failure(.emptyUsername))
		XCTAssertEqual(
			AuthValidation.validateAuthUsername("A"), .failure(.usernameTooShort(minimumLength: 2)))
		let longName = String(repeating: "a", count: 33)
		XCTAssertEqual(
			AuthValidation.validateAuthUsername(longName), .failure(.usernameTooLong(maximumLength: 32)))
	}

	func testAuthModeTitlesAndErrorDescriptionsAreNonEmpty() {
		XCTAssertEqual(AuthMode.signIn.title, "Sign In")
		XCTAssertEqual(AuthMode.createAccount.title, "Create Account")
		XCTAssertFalse(AuthMode.signIn.submitButtonTitle.isEmpty)
		XCTAssertFalse(AuthMode.createAccount.submitButtonTitle.isEmpty)

		let errorsToCheck: [AuthError] = [
			.authenticationRequired,
			.emptyEmail,
			.invalidEmailFormat,
			.emptyPassword,
			.weakPassword(minimumLength: 6),
			.passwordsDoNotMatch,
			.emptyUsername,
			.usernameTooShort(minimumLength: 2),
			.usernameTooLong(maximumLength: 32),
			.invalidCredentials,
			.emailAlreadyInUse,
			.requiresRecentLogin,
			.networkUnavailable,
			.operationFailed("Timeout"),
		]
		for authError in errorsToCheck {
			XCTAssertFalse((authError.errorDescription ?? "").isEmpty)
		}
	}
}

// -----------------------------------------------------------------------------
// 2. InMemoryAuthService Tests
// -----------------------------------------------------------------------------

final class InMemoryAuthServiceTests: XCTestCase {
	private final class SessionHistoryBox: @unchecked Sendable {
		private let lock = NSLock()
		private var states: [AuthSessionState] = []

		func append(_ state: AuthSessionState) {
			lock.withLock { states.append(state) }
		}

		func snapshot() -> [AuthSessionState] {
			lock.withLock { states }
		}
	}

	func testCreateAccountSignOutAndSignInBroadcastsSessionUpdates() async throws {
		let service = InMemoryAuthService()
		let history = SessionHistoryBox()
		let observerTask = Task {
			for await session in service.observeSession() {
				history.append(session)
			}
		}
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(25))
		XCTAssertEqual(service.currentSession(), .signedOut)

		let created = try await service.createAccount(
			email: "  Alice@Example.com ",
			password: "password123",
			username: "Alice"
		)
		XCTAssertEqual(created.email, "alice@example.com")
		XCTAssertEqual(created.displayName, "Alice")
		XCTAssertEqual(service.currentSession(), .signedIn(created))

		do {
			_ = try await service.createAccount(
				email: "alice@example.com",
				password: "password123",
				username: "Alice2"
			)
			XCTFail("Expected emailAlreadyInUse error")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .emailAlreadyInUse)
		}

		try await service.signOut()
		XCTAssertEqual(service.currentSession(), .signedOut)

		do {
			_ = try await service.signIn(email: "alice@example.com", password: "wrong-password")
			XCTFail("Expected invalidCredentials error")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .invalidCredentials)
		}

		let signedInAccount = try await service.signIn(
			email: "ALICE@example.com",
			password: "password123"
		)
		XCTAssertEqual(signedInAccount, created)
		try await Task.sleep(for: .milliseconds(25))

		let observed = history.snapshot()
		XCTAssertEqual(
			observed,
			[.signedOut, .signedIn(created), .signedOut, .signedIn(created)]
		)
	}

	func testPasswordResetAndPendingEmailUpdateDoNotMutateEmailImmediately() async throws {
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let service = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "secret123", account: account)
			],
			initialSession: .signedOut
		)

		try await service.sendPasswordReset(email: " Alice@Example.com ")
		XCTAssertEqual(service.recordedPasswordResetEmails(), ["alice@example.com"])

		do {
			try await service.requestEmailUpdate(newEmail: "new@example.com")
			XCTFail("Expected authenticationRequired while signed out")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .authenticationRequired)
		}

		_ = try await service.signIn(email: "alice@example.com", password: "secret123")
		try await service.requestEmailUpdate(newEmail: "  NEW@example.com ")
		XCTAssertEqual(service.recordedPendingEmailUpdates(), ["new@example.com"])
		XCTAssertEqual(service.currentSession(), .signedIn(account))
	}

	func testDeleteAccountRequiresReauthenticationWhenConfigured() async throws {
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let service = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "secret123", account: account)
			],
			initialSession: .signedIn(account)
		)
		service.setRequiresRecentLoginOnDelete(true)

		do {
			try await service.deleteAuthenticatedUser()
			XCTFail("Expected requiresRecentLogin error")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .requiresRecentLogin)
		}

		do {
			try await service.reauthenticate(password: "wrong")
			XCTFail("Expected invalidCredentials error")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .invalidCredentials)
		}

		try await service.reauthenticate(password: "secret123")
		try await service.deleteAuthenticatedUser()
		XCTAssertEqual(service.recordedDeletedUids(), ["uid-1"])
		XCTAssertEqual(service.currentSession(), .signedOut)
	}
}

// -----------------------------------------------------------------------------
// 3. AuthViewModel State & Validation Tests
// -----------------------------------------------------------------------------

@MainActor
final class AuthViewModelTests: XCTestCase {
	private func makeSeededService() -> (service: InMemoryAuthService, account: AuthenticatedAccount)
	{
		let account = AuthenticatedAccount(
			uid: "uid-alice", email: "alice@example.com", displayName: "Alice")
		let service = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "password123", account: account)
			]
		)
		return (service, account)
	}

	func testInitialStateAndModeSwitchingClearsTransientFields() {
		let service = InMemoryAuthService()
		let viewModel = AuthViewModel(authService: service)

		XCTAssertEqual(viewModel.mode, .signIn)
		XCTAssertFalse(viewModel.isCreateAccountMode)
		XCTAssertFalse(viewModel.canSubmit)

		viewModel.emailInput = "bad"
		viewModel.confirmPasswordInput = "123456"
		viewModel.selectMode(.createAccount)

		XCTAssertEqual(viewModel.mode, .createAccount)
		XCTAssertTrue(viewModel.isCreateAccountMode)
		XCTAssertNil(viewModel.errorMessage)
		XCTAssertNil(viewModel.statusMessage)
		XCTAssertTrue(viewModel.confirmPasswordInput.isEmpty)
	}

	func testSignInValidationAndSuccessFlow() async {
		let seeded = makeSeededService()
		var callbackAccount: AuthenticatedAccount?
		let viewModel = AuthViewModel(authService: seeded.service) { account in
			callbackAccount = account
		}

		viewModel.emailInput = "not-an-email"
		viewModel.passwordInput = "password123"
		await viewModel.submit()
		XCTAssertEqual(viewModel.errorMessage, AuthError.invalidEmailFormat.errorDescription)
		XCTAssertNil(viewModel.authenticatedAccount)

		viewModel.emailInput = "alice@example.com"
		viewModel.passwordInput = ""
		await viewModel.submit()
		XCTAssertEqual(viewModel.errorMessage, AuthError.emptyPassword.errorDescription)

		viewModel.passwordInput = "password123"
		XCTAssertTrue(viewModel.canSubmit)
		await viewModel.submit()

		XCTAssertEqual(viewModel.authenticatedAccount, seeded.account)
		XCTAssertEqual(callbackAccount, seeded.account)
		XCTAssertNil(viewModel.errorMessage)
		XCTAssertFalse(viewModel.isSubmitting)
	}

	func testSignInFailureSurfacesProviderError() async {
		let seeded = makeSeededService()
		let viewModel = AuthViewModel(authService: seeded.service)

		viewModel.emailInput = "alice@example.com"
		viewModel.passwordInput = "wrongpass"
		await viewModel.submit()
		XCTAssertEqual(viewModel.errorMessage, AuthError.invalidCredentials.errorDescription)
		XCTAssertNil(viewModel.authenticatedAccount)

		seeded.service.setConfiguredError(AuthError.networkUnavailable)
		viewModel.passwordInput = "password123"
		await viewModel.submit()
		XCTAssertEqual(viewModel.errorMessage, AuthError.networkUnavailable.errorDescription)
	}

	func testCreateAccountValidationAndSuccessFlow() async throws {
		let service = InMemoryAuthService()
		var callbackAccount: AuthenticatedAccount?
		let viewModel = AuthViewModel(authService: service, initialMode: .createAccount) { account in
			callbackAccount = account
		}

		viewModel.usernameInput = "A"
		viewModel.emailInput = "bob@example.com"
		viewModel.passwordInput = "secret123"
		viewModel.confirmPasswordInput = "secret123"
		await viewModel.submit()
		XCTAssertEqual(
			viewModel.errorMessage, AuthError.usernameTooShort(minimumLength: 2).errorDescription)

		viewModel.usernameInput = "Bob"
		viewModel.passwordInput = "123"
		viewModel.confirmPasswordInput = "123"
		await viewModel.submit()
		XCTAssertEqual(
			viewModel.errorMessage, AuthError.weakPassword(minimumLength: 6).errorDescription)

		viewModel.passwordInput = "secret123"
		viewModel.confirmPasswordInput = "mismatch"
		await viewModel.submit()
		XCTAssertEqual(viewModel.errorMessage, AuthError.passwordsDoNotMatch.errorDescription)

		viewModel.confirmPasswordInput = "secret123"
		await viewModel.submit()

		let createdAccount = try XCTUnwrap(callbackAccount)
		XCTAssertEqual(viewModel.authenticatedAccount?.email, "bob@example.com")
		XCTAssertEqual(viewModel.authenticatedAccount?.displayName, "Bob")
		XCTAssertEqual(createdAccount, viewModel.authenticatedAccount)
		XCTAssertEqual(service.currentSession(), .signedIn(createdAccount))
	}

	func testForgotPasswordValidatesEmailAndShowsStatusBanner() async {
		let seeded = makeSeededService()
		let viewModel = AuthViewModel(authService: seeded.service)

		viewModel.emailInput = "bad-email"
		await viewModel.sendPasswordReset()
		XCTAssertEqual(viewModel.errorMessage, AuthError.invalidEmailFormat.errorDescription)
		XCTAssertTrue(seeded.service.recordedPasswordResetEmails().isEmpty)

		viewModel.emailInput = "  Alice@Example.com "
		await viewModel.sendPasswordReset()
		XCTAssertEqual(seeded.service.recordedPasswordResetEmails(), ["alice@example.com"])
		XCTAssertEqual(viewModel.statusMessage, AuthFlowDisplayCopy.passwordResetSentMessage)
		XCTAssertNil(viewModel.errorMessage)

		viewModel.dismissFeedback()
		XCTAssertNil(viewModel.statusMessage)
		XCTAssertNil(viewModel.errorMessage)
	}
}
