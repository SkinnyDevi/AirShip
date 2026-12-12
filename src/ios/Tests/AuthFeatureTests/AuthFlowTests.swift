import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureAuth
import AirShipTestSupport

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

	func testValidateAuthPasswordEnforcesPolicyAndPreservesSpaces() {
		XCTAssertEqual(AuthValidation.validateAuthPassword(""), .failure(.emptyPassword))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("Ab1!567"),
			.failure(.weakPassword(minimumLength: 8)))
		let oversizedPassword = "Aa1!" + String(repeating: "x", count: 4093)
		XCTAssertEqual(
			AuthValidation.validateAuthPassword(oversizedPassword),
			.failure(.passwordTooLong(maximumLength: 4096)))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("lowercase1!"),
			.failure(.passwordMissingUppercase))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("UPPERCASE1!"),
			.failure(.passwordMissingLowercase))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("NoNumbersHere!"),
			.failure(.passwordMissingNumeric))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("NoSpecial123"),
			.failure(.passwordMissingSpecialCharacter))
		XCTAssertEqual(AuthValidation.validateAuthPassword("Secret123!"), .success("Secret123!"))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("  Secret123!  "), .success("  Secret123!  "))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("abc", enforceMinimumLength: false), .success("abc"))
		XCTAssertEqual(
			AuthValidation.validateAuthPassword("", enforceMinimumLength: false), .failure(.emptyPassword)
		)
	}

	func testEvaluatePasswordRequirementsReportsIndividualRules() {
		let partial = AuthValidation.evaluatePasswordRequirements("abc123")
		XCTAssertFalse(partial.hasMinimumLength)
		XCTAssertTrue(partial.hasMaximumLength)
		XCTAssertFalse(partial.hasUppercase)
		XCTAssertTrue(partial.hasLowercase)
		XCTAssertTrue(partial.hasNumeric)
		XCTAssertFalse(partial.hasSpecialCharacter)
		XCTAssertFalse(partial.satisfiesAll)

		let valid = AuthValidation.evaluatePasswordRequirements("AirShip#2026")
		XCTAssertTrue(valid.satisfiesAll)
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
			.weakPassword(minimumLength: 8),
			.passwordTooLong(maximumLength: 4096),
			.passwordMissingUppercase,
			.passwordMissingLowercase,
			.passwordMissingNumeric,
			.passwordMissingSpecialCharacter,
			.passwordsDoNotMatch,
			.emptyUsername,
			.usernameTooShort(minimumLength: 2),
			.usernameTooLong(maximumLength: 32),
			.invalidCredentials,
			.accountNotFound,
			.emailDomainNotFound,
			.emailAlreadyInUse,
			.requiresRecentLogin,
			.tooManyRequests,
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
			password: "Password123!",
			username: "Alice"
		)
		XCTAssertEqual(created.email, "alice@example.com")
		XCTAssertEqual(created.displayName, "Alice")
		XCTAssertEqual(service.currentSession(), .signedIn(created))

		do {
			_ = try await service.createAccount(
				email: "alice@example.com",
				password: "Password123!",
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
			password: "Password123!"
		)
		XCTAssertEqual(signedInAccount, created)
		try await Task.sleep(for: .milliseconds(25))

		let observed = history.snapshot()
		XCTAssertEqual(
			observed,
			[.signedOut, .signedIn(created), .signedOut, .signedIn(created)]
		)
	}

	func testPasswordResetRecordsNormalizedEmail() async throws {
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

	func testChangePasswordValidatesCurrentAndNewPasswordAndUpdatesCredentials() async throws {
		let account = AuthenticatedAccount(
			uid: "uid-1", email: "alice@example.com", displayName: "Alice")
		let service = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "secret123", account: account)
			],
			initialSession: .signedIn(account)
		)

		do {
			try await service.changePassword(currentPassword: "wrong", newPassword: "NewPassword1!")
			XCTFail("Expected invalidCredentials error")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .invalidCredentials)
		}

		do {
			try await service.changePassword(currentPassword: "secret123", newPassword: "weak")
			XCTFail("Expected weakPassword error")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .weakPassword(minimumLength: 8))
		}

		try await service.changePassword(currentPassword: "secret123", newPassword: "NewPassword1!")
		try await service.signOut()

		do {
			_ = try await service.signIn(email: "alice@example.com", password: "secret123")
			XCTFail("Expected old password to be rejected")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .invalidCredentials)
		}

		let reSignedIn = try await service.signIn(
			email: "alice@example.com", password: "NewPassword1!")
		XCTAssertEqual(reSignedIn, account)
	}

	func testSignInAndPasswordResetThrowAccountNotFoundForUnregisteredEmail() async {
		let service = InMemoryAuthService()

		do {
			_ = try await service.signIn(email: "missing@example.com", password: "Password123!")
			XCTFail("Expected accountNotFound error on signIn")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .accountNotFound)
		} catch {
			XCTFail("Unexpected error: \(error)")
		}

		do {
			try await service.sendPasswordReset(email: "missing@example.com")
			XCTFail("Expected accountNotFound error on sendPasswordReset")
		} catch let authError as AuthError {
			XCTAssertEqual(authError, .accountNotFound)
		} catch {
			XCTFail("Unexpected error: \(error)")
		}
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
		viewModel.passwordInput = "Secret123!"
		viewModel.confirmPasswordInput = "Secret123!"
		await viewModel.submit()
		XCTAssertEqual(
			viewModel.errorMessage, AuthError.usernameTooShort(minimumLength: 2).errorDescription)

		viewModel.usernameInput = "Bob"
		viewModel.passwordInput = "123"
		viewModel.confirmPasswordInput = "123"
		await viewModel.submit()
		XCTAssertEqual(
			viewModel.errorMessage, AuthError.weakPassword(minimumLength: 8).errorDescription)

		viewModel.passwordInput = "Secret123!"
		viewModel.confirmPasswordInput = "mismatch"
		await viewModel.submit()
		XCTAssertEqual(viewModel.errorMessage, AuthError.passwordsDoNotMatch.errorDescription)

		viewModel.confirmPasswordInput = "Secret123!"
		await viewModel.submit()

		let createdAccount = try XCTUnwrap(callbackAccount)
		XCTAssertEqual(viewModel.authenticatedAccount?.email, "bob@example.com")
		XCTAssertEqual(viewModel.authenticatedAccount?.displayName, "Bob")
		XCTAssertEqual(createdAccount, viewModel.authenticatedAccount)
		XCTAssertEqual(service.currentSession(), .signedIn(createdAccount))
	}

	func testCreateAccountCanSubmitRequiresAllValidationRulesAndMatchingPasswords() {
		let viewModel = AuthViewModel(authService: InMemoryAuthService(), initialMode: .createAccount)

		viewModel.usernameInput = "A"
		viewModel.emailInput = "bob@example.com"
		viewModel.passwordInput = "Secret123!"
		viewModel.confirmPasswordInput = "Secret123!"
		XCTAssertFalse(viewModel.canSubmit)

		viewModel.usernameInput = "Bob"
		viewModel.emailInput = "invalid-email"
		XCTAssertFalse(viewModel.canSubmit)

		viewModel.emailInput = "bob@example.com"
		viewModel.passwordInput = "secret123!"
		viewModel.confirmPasswordInput = "secret123!"
		XCTAssertFalse(viewModel.canSubmit)

		viewModel.passwordInput = "Secret123!"
		viewModel.confirmPasswordInput = "Different123!"
		XCTAssertFalse(viewModel.canSubmit)

		viewModel.confirmPasswordInput = "Secret123!"
		XCTAssertTrue(viewModel.canSubmit)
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

// -----------------------------------------------------------------------------
// 4. ForgotPasswordViewModel Decoupled Flow Tests
// -----------------------------------------------------------------------------

private final class StubPasswordResetSender: PasswordResetSending, @unchecked Sendable {
	private let lock = NSLock()
	private var recordedEmails: [String] = []
	private var pendingError: Error?

	func setError(_ error: Error?) {
		lock.withLock { pendingError = error }
	}

	func sentEmails() -> [String] {
		lock.withLock { recordedEmails }
	}

	func sendPasswordReset(email: String) async throws {
		let errorToThrow = lock.withLock { pendingError }
		if let errorToThrow {
			throw errorToThrow
		}
		lock.withLock { recordedEmails.append(email) }
	}
}

@MainActor
final class ForgotPasswordViewModelTests: XCTestCase {
	func testForgotPasswordViewModelDependsOnlyOnPasswordResetSendingAndNormalizesEmail() async {
		let resetSender = StubPasswordResetSender()
		let viewModel = ForgotPasswordViewModel(
			passwordResetService: resetSender,
			initialEmail: "  Alice@Example.com  "
		)

		XCTAssertEqual(viewModel.emailInput, "Alice@Example.com")
		XCTAssertTrue(viewModel.canSubmit)
		XCTAssertFalse(viewModel.didSendResetEmail)

		await viewModel.sendResetEmail()

		XCTAssertEqual(resetSender.sentEmails(), ["alice@example.com"])
		XCTAssertEqual(viewModel.emailInput, "alice@example.com")
		XCTAssertTrue(viewModel.didSendResetEmail)
		XCTAssertEqual(viewModel.statusMessage, AuthFlowDisplayCopy.passwordResetSentMessage)
		XCTAssertNil(viewModel.errorMessage)
		XCTAssertFalse(viewModel.isSubmitting)
	}

	func testForgotPasswordViewModelRejectsInvalidEmailAndSurfacesRateLimitError() async {
		let resetSender = StubPasswordResetSender()
		let viewModel = ForgotPasswordViewModel(passwordResetService: resetSender)

		XCTAssertFalse(viewModel.canSubmit)
		await viewModel.sendResetEmail()
		XCTAssertEqual(viewModel.errorMessage, AuthError.emptyEmail.errorDescription)
		XCTAssertFalse(viewModel.didSendResetEmail)
		XCTAssertTrue(resetSender.sentEmails().isEmpty)

		viewModel.emailInput = "bad-email"
		await viewModel.sendResetEmail()
		XCTAssertEqual(viewModel.errorMessage, AuthError.invalidEmailFormat.errorDescription)
		XCTAssertTrue(resetSender.sentEmails().isEmpty)

		resetSender.setError(AuthError.tooManyRequests)
		viewModel.emailInput = "alice@example.com"
		await viewModel.sendResetEmail()
		XCTAssertEqual(viewModel.errorMessage, AuthError.tooManyRequests.errorDescription)
		XCTAssertNil(viewModel.statusMessage)
		XCTAssertFalse(viewModel.didSendResetEmail)
	}

	func testAuthViewModelCreatesPrefilledForgotPasswordViewModelWithInjectedResetSender() async {
		let authService = InMemoryAuthService()
		let resetSender = StubPasswordResetSender()
		let authViewModel = AuthViewModel(
			authService: authService,
			passwordResetService: resetSender
		)
		authViewModel.emailInput = "  Bob@Example.com "

		let forgotViewModel = authViewModel.makeForgotPasswordViewModel()
		await forgotViewModel.sendResetEmail()

		XCTAssertEqual(resetSender.sentEmails(), ["bob@example.com"])
		XCTAssertTrue(authService.recordedPasswordResetEmails().isEmpty)
		XCTAssertTrue(forgotViewModel.didSendResetEmail)
	}
}

// -----------------------------------------------------------------------------
// 5. Email Domain & Existence Gate Tests
// -----------------------------------------------------------------------------

private final class RecordingEmailDomainValidator: EmailDomainValidating, @unchecked Sendable {
	private let lock = NSLock()
	private var validatedEmails: [String] = []
	private var errorToThrow: Error?

	init(errorToThrow: Error? = nil) {
		self.errorToThrow = errorToThrow
	}

	func recordedEmails() -> [String] {
		lock.withLock { validatedEmails }
	}

	func ensureDomainCanReceiveEmail(for normalizedEmail: String) async throws {
		let pendingError = lock.withLock {
			validatedEmails.append(normalizedEmail)
			return errorToThrow
		}
		if let pendingError {
			throw pendingError
		}
	}
}

final class EmailDomainValidationTests: XCTestCase {
	func testEmailDomainParserExtractsLowercasedDomainAndRejectsMalformed() throws {
		XCTAssertEqual(
			try EmailDomainParser.extractDomain(from: " Alice@Example.COM "),
			"example.com"
		)
		XCTAssertThrowsError(try EmailDomainParser.extractDomain(from: "invalid")) { error in
			XCTAssertEqual(error as? AuthError, .invalidEmailFormat)
		}
	}

	func testMxRecordInspectorRejectsNullMxAndAcceptsNonRootExchange() {
		XCTAssertFalse(MxRecordInspector.isValidMailExchangeRecord(Data()))
		XCTAssertFalse(MxRecordInspector.isValidMailExchangeRecord(Data([0x00, 0x00])))
		XCTAssertFalse(MxRecordInspector.isValidMailExchangeRecord(Data([0x00, 0x00, 0x00])))
		XCTAssertTrue(
			MxRecordInspector.isValidMailExchangeRecord(
				Data([0x00, 0x0A, 0x04, 0x6D, 0x61, 0x69, 0x6C, 0x00])
			)
		)
	}

	@MainActor
	func testAuthFlowsValidateEmailDomainBeforeSubmittingToServices() async {
		let domainValidator = RecordingEmailDomainValidator(errorToThrow: AuthError.emailDomainNotFound)
		let authService = InMemoryAuthService()
		let resetSender = StubPasswordResetSender()

		let signInModel = AuthViewModel(
			authService: authService,
			passwordResetService: resetSender,
			emailDomainValidator: domainValidator
		)
		signInModel.emailInput = "nobody@fake-domain.invalid"
		signInModel.passwordInput = "Secret123!"
		await signInModel.submit()
		XCTAssertEqual(signInModel.errorMessage, AuthError.emailDomainNotFound.errorDescription)
		XCTAssertNil(signInModel.authenticatedAccount)

		await signInModel.sendPasswordReset()
		XCTAssertEqual(signInModel.errorMessage, AuthError.emailDomainNotFound.errorDescription)
		XCTAssertTrue(resetSender.sentEmails().isEmpty)

		let forgotModel = signInModel.makeForgotPasswordViewModel()
		await forgotModel.sendResetEmail()
		XCTAssertEqual(forgotModel.errorMessage, AuthError.emailDomainNotFound.errorDescription)
		XCTAssertFalse(forgotModel.didSendResetEmail)
		XCTAssertTrue(resetSender.sentEmails().isEmpty)

		signInModel.selectMode(.createAccount)
		signInModel.usernameInput = "Alice"
		signInModel.confirmPasswordInput = "Secret123!"
		await signInModel.submit()
		XCTAssertEqual(signInModel.errorMessage, AuthError.emailDomainNotFound.errorDescription)
		XCTAssertEqual(authService.currentSession(), .signedOut)

		XCTAssertEqual(
			domainValidator.recordedEmails(),
			[
				"nobody@fake-domain.invalid",
				"nobody@fake-domain.invalid",
				"nobody@fake-domain.invalid",
				"nobody@fake-domain.invalid",
			]
		)
	}

	@MainActor
	func testAuthAndForgotPasswordViewModelsSurfaceAccountNotFoundError() async {
		let authService = InMemoryAuthService()
		let authViewModel = AuthViewModel(authService: authService)
		authViewModel.emailInput = "missing@example.com"
		authViewModel.passwordInput = "Secret123!"
		await authViewModel.submit()
		XCTAssertEqual(authViewModel.errorMessage, AuthError.accountNotFound.errorDescription)

		let forgotViewModel = authViewModel.makeForgotPasswordViewModel()
		await forgotViewModel.sendResetEmail()
		XCTAssertEqual(forgotViewModel.errorMessage, AuthError.accountNotFound.errorDescription)
		XCTAssertFalse(forgotViewModel.didSendResetEmail)
	}
}
