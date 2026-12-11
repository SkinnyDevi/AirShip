import Combine
import Foundation

@MainActor
public final class ForgotPasswordViewModel: ObservableObject {
	@Published public var emailInput: String
	@Published public private(set) var isSubmitting: Bool = false
	@Published public private(set) var errorMessage: String?
	@Published public private(set) var statusMessage: String?
	@Published public private(set) var didSendResetEmail: Bool = false

	public var canSubmit: Bool {
		!emailInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSubmitting
	}

	private let passwordResetService: any PasswordResetSending

	public init(
		passwordResetService: any PasswordResetSending,
		initialEmail: String = ""
	) {
		self.passwordResetService = passwordResetService
		self.emailInput = initialEmail.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	public func prepare(initialEmail: String = "") {
		let trimmedEmail = initialEmail.trimmingCharacters(in: .whitespacesAndNewlines)
		if !trimmedEmail.isEmpty {
			emailInput = trimmedEmail
		}
		didSendResetEmail = false
		dismissFeedback()
	}

	public func sendResetEmail() async {
		guard !isSubmitting else { return }
		isSubmitting = true
		defer { isSubmitting = false }

		do {
			let normalizedEmail = try AuthValidation.validateAuthEmail(emailInput).get()
			emailInput = normalizedEmail
			try await passwordResetService.sendPasswordReset(email: normalizedEmail)
			recordSuccess()
		} catch {
			recordFailure(error)
		}
	}

	public func dismissFeedback() {
		errorMessage = nil
		statusMessage = nil
	}

	private func recordSuccess() {
		didSendResetEmail = true
		errorMessage = nil
		statusMessage = AuthFlowDisplayCopy.passwordResetSentMessage
	}

	private func recordFailure(_ error: Error) {
		didSendResetEmail = false
		statusMessage = nil
		errorMessage = error.localizedDescription
	}
}
