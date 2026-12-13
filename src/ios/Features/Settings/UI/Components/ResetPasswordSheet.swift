import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct ResetPasswordSheet: View {
	@Binding public var currentPasswordDraft: String
	@Binding public var newPasswordDraft: String
	@Binding public var confirmNewPasswordDraft: String
	public let requirements: PasswordRequirementStatus
	public let passwordsMatch: Bool
	public let isSubmitting: Bool
	public let canSubmit: Bool
	public let errorMessage: String?
	public let onDismissError: (() -> Void)?
	public let onConfirmReset: () -> Void
	public let onSendResetEmail: (() -> Void)?
	public let onCancel: () -> Void

	public init(
		currentPasswordDraft: Binding<String>,
		newPasswordDraft: Binding<String>,
		confirmNewPasswordDraft: Binding<String>,
		requirements: PasswordRequirementStatus,
		passwordsMatch: Bool,
		isSubmitting: Bool,
		canSubmit: Bool,
		errorMessage: String?,
		onDismissError: (() -> Void)? = nil,
		onConfirmReset: @escaping () -> Void,
		onSendResetEmail: (() -> Void)? = nil,
		onCancel: @escaping () -> Void
	) {
		self._currentPasswordDraft = currentPasswordDraft
		self._newPasswordDraft = newPasswordDraft
		self._confirmNewPasswordDraft = confirmNewPasswordDraft
		self.requirements = requirements
		self.passwordsMatch = passwordsMatch
		self.isSubmitting = isSubmitting
		self.canSubmit = canSubmit
		self.errorMessage = errorMessage
		self.onDismissError = onDismissError
		self.onConfirmReset = onConfirmReset
		self.onSendResetEmail = onSendResetEmail
		self.onCancel = onCancel
	}

	public var body: some View {
		NavigationStack {
			ZStack {
				AirShipTheme.primaryDarkBackground.ignoresSafeArea()
				sheetContent
			}
			.navigationTitle(AirShipLocalization.string("Reset Password"))
			#if os(iOS)
				.navigationBarTitleDisplayMode(.inline)
			#endif
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(AirShipLocalization.string("Cancel"), action: onCancel)
						.foregroundStyle(AirShipTheme.accentCyan)
				}
			}
		}
	}

	private var sheetContent: some View {
		ScrollView(showsIndicators: false) {
			VStack(spacing: 18) {
				headerSection
				errorBannerIfNeeded
				passwordFormCard
				forgotCurrentPasswordButtonIfNeeded
			}
			.padding()
		}
	}

	private var headerSection: some View {
		VStack(spacing: 8) {
			Image(systemName: "key.fill")
				.font(.system(size: 36))
				.foregroundStyle(AirShipTheme.accentCyan)

			Text(airshipLocalized: "Update Account Password")
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)

			Text(airshipLocalized: "Enter your current password and choose a strong new password.")
				.font(.subheadline)
				.foregroundStyle(AirShipTheme.textSecondary)
				.multilineTextAlignment(.center)
		}
	}

	@ViewBuilder
	private var errorBannerIfNeeded: some View {
		if let errorMessage {
			AirShipFeedbackCard(
				message: errorMessage,
				color: .red,
				onDismiss: onDismissError
			)
		}
	}

	private var passwordFormCard: some View {
		VStack(spacing: 12) {
			securePasswordField(
				AirShipLocalization.string("Current password"),
				text: $currentPasswordDraft
			)
			securePasswordField(
				AirShipLocalization.string("New password"),
				text: $newPasswordDraft
			)
			securePasswordField(
				AirShipLocalization.string("Confirm new password"),
				text: $confirmNewPasswordDraft
			)
			PasswordRequirementsChecklistView(
				requirements: requirements,
				passwordsMatch: passwordsMatch
			)
			.padding(.top, 4)
			submitButton
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private func securePasswordField(_ title: String, text: Binding<String>) -> some View {
		SecureField(title, text: text)
			.foregroundStyle(AirShipTheme.textPrimary)
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))
	}

	@ViewBuilder
	private var forgotCurrentPasswordButtonIfNeeded: some View {
		if let onSendResetEmail {
			Button(
				AirShipLocalization.string("Forgot current password? Send reset email"),
				action: onSendResetEmail
			)
			.font(.subheadline.weight(.medium))
			.foregroundStyle(AirShipTheme.accentCyan)
			.disabled(isSubmitting)
		}
	}

	private var submitButton: some View {
		Button(action: onConfirmReset) {
			submitButtonLabel
		}
		.buttonStyle(.plain)
		.disabled(!canSubmit)
		.opacity(canSubmit ? 1.0 : 0.6)
		.padding(.top, 4)
	}

	private var submitButtonLabel: some View {
		HStack(spacing: 8) {
			if isSubmitting {
				ProgressView()
					.tint(AirShipTheme.onAccentForeground)
			}

			Text(
				isSubmitting
					? AirShipLocalization.string("Updating...")
					: AirShipLocalization.string("Reset Password")
			)
			.font(.headline)
		}
		.foregroundStyle(AirShipTheme.onAccentForeground)
		.frame(maxWidth: .infinity)
		.padding(.vertical, 12)
		.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
	}
}
