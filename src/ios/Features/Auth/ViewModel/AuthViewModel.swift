import AirShipDomain
import Combine
import Foundation

public enum AuthFlowDisplayCopy {
	public static var passwordResetSentMessage: String {
		AirShipLocalization.string("Password reset email sent. Check your inbox.")
	}
}

@MainActor
public final class AuthViewModel: ObservableObject {
	@Published public private(set) var mode: AuthMode
	@Published public var emailInput: String = ""
	@Published public var passwordInput: String = ""
	@Published public var confirmPasswordInput: String = ""
	@Published public var usernameInput: String = ""
	@Published public private(set) var isSubmitting: Bool = false
	@Published public private(set) var errorMessage: String?
	@Published public private(set) var statusMessage: String?
	@Published public private(set) var authenticatedAccount: AuthenticatedAccount?

	public var isCreateAccountMode: Bool {
		mode == .createAccount
	}

	public var passwordRequirements: PasswordRequirementStatus {
		AuthValidation.evaluatePasswordRequirements(passwordInput)
	}

	public var doPasswordsMatch: Bool {
		!passwordInput.isEmpty && passwordInput == confirmPasswordInput
	}

	public var canSubmit: Bool {
		let hasEmail = !emailInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		let hasPassword = !passwordInput.isEmpty
		guard hasEmail, hasPassword, !isSubmitting else { return false }
		guard isCreateAccountMode else { return true }
		return canSubmitCreateAccount
	}

	private var canSubmitCreateAccount: Bool {
		let hasValidUsername = (try? AuthValidation.validateAuthUsername(usernameInput).get()) != nil
		let hasValidEmail = (try? AuthValidation.validateAuthEmail(emailInput).get()) != nil
		return hasValidUsername
			&& hasValidEmail
			&& passwordRequirements.satisfiesAll
			&& doPasswordsMatch
	}

	private let authService: any AuthAuthenticating
	private let passwordResetService: any PasswordResetSending
	private let emailDomainValidator: any EmailDomainValidating
	private let onAuthenticated: @MainActor (AuthenticatedAccount) -> Void

	public init(
		authService: any AuthAuthenticating,
		passwordResetService: (any PasswordResetSending)? = nil,
		emailDomainValidator: any EmailDomainValidating = AllowAllEmailDomainValidator(),
		initialMode: AuthMode = .signIn,
		onAuthenticated: @escaping @MainActor (AuthenticatedAccount) -> Void = { _ in }
	) {
		self.authService = authService
		self.passwordResetService = passwordResetService ?? authService
		self.emailDomainValidator = emailDomainValidator
		self.mode = initialMode
		self.onAuthenticated = onAuthenticated
	}

	public func selectMode(_ updatedMode: AuthMode) {
		mode = updatedMode
		confirmPasswordInput = ""
		errorMessage = nil
		statusMessage = nil
	}

	public func submit() async {
		guard !isSubmitting else { return }
		isSubmitting = true
		defer { isSubmitting = false }

		switch mode {
		case .signIn:
			await performSignIn()
		case .createAccount:
			await performCreateAccount()
		}
	}

	public func makeForgotPasswordViewModel() -> ForgotPasswordViewModel {
		ForgotPasswordViewModel(
			passwordResetService: passwordResetService,
			emailDomainValidator: emailDomainValidator,
			initialEmail: emailInput
		)
	}

	public func sendPasswordReset() async {
		guard !isSubmitting else { return }
		isSubmitting = true
		defer { isSubmitting = false }

		do {
			let normalizedEmail = try AuthValidation.validateAuthEmail(emailInput).get()
			try await emailDomainValidator.ensureDomainCanReceiveEmail(for: normalizedEmail)
			try await passwordResetService.sendPasswordReset(email: normalizedEmail)
			errorMessage = nil
			statusMessage = AuthFlowDisplayCopy.passwordResetSentMessage
		} catch {
			recordFailure(error)
		}
	}

	public func dismissFeedback() {
		errorMessage = nil
		statusMessage = nil
	}

	private func performSignIn() async {
		do {
			let normalizedEmail = try AuthValidation.validateAuthEmail(emailInput).get()
			let password = try AuthValidation.validateAuthPassword(
				passwordInput, enforceMinimumLength: false
			).get()

			try await emailDomainValidator.ensureDomainCanReceiveEmail(for: normalizedEmail)
			let account = try await authService.signIn(email: normalizedEmail, password: password)
			completeAuthentication(account)
		} catch {
			recordFailure(error)
		}
	}

	private func performCreateAccount() async {
		do {
			let username = try AuthValidation.validateAuthUsername(usernameInput).get()
			let email = try AuthValidation.validateAuthEmail(emailInput).get()
			let password = try AuthValidation.validateAuthPassword(
				passwordInput, enforceMinimumLength: true
			).get()

			try AuthValidation.validatePasswordConfirmation(
				password: password, confirmation: confirmPasswordInput
			).get()
			try await emailDomainValidator.ensureDomainCanReceiveEmail(for: email)

			let account = try await authService.createAccount(
				email: email, password: password, username: username)
			completeAuthentication(account)
		} catch {
			recordFailure(error)
		}
	}

	private func completeAuthentication(_ account: AuthenticatedAccount) {
		authenticatedAccount = account
		errorMessage = nil
		statusMessage = nil
		onAuthenticated(account)
	}

	private func recordFailure(_ error: Error) {
		statusMessage = nil
		errorMessage = error.localizedDescription
	}
}
