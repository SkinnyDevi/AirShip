import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct AuthFlowSheetView: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject public var viewModel: AuthViewModel
	@State private var isForgotPasswordPresented = false
	@State private var forgotPasswordViewModel: ForgotPasswordViewModel?
	private let onDismiss: (() -> Void)?

	public init(
		viewModel: AuthViewModel,
		onDismiss: (() -> Void)? = nil
	) {
		self.viewModel = viewModel
		self.onDismiss = onDismiss
	}

	public var body: some View {
		NavigationStack {
			ZStack {
				AirShipTheme.primaryDarkBackground.ignoresSafeArea()
				sheetScrollContent
			}
			.navigationTitle(viewModel.mode.title)
			#if os(iOS)
				.navigationBarTitleDisplayMode(.inline)
			#endif
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button(AirShipLocalization.string("Close")) { closeSheet() }
						.foregroundStyle(AirShipTheme.accentCyan)
				}
			}
		}
		.onChange(of: viewModel.authenticatedAccount) { _, account in
			if account != nil {
				closeSheet()
			}
		}
		.sheet(isPresented: $isForgotPasswordPresented) {
			forgotPasswordSheetContent
		}
	}

	private var sheetScrollContent: some View {
		ScrollView(showsIndicators: false) {
			VStack(spacing: 18) {
				headerSection
				modeSelector
				feedbackBannerIfPresent
				credentialsCard
				forgotPasswordButtonIfNeeded
			}
			.padding()
		}
	}

	private var headerSection: some View {
		VStack(spacing: 8) {
			Image(systemName: "person.badge.shield.checkmark.fill")
				.font(.system(size: 40))
				.foregroundStyle(AirShipTheme.accentCyan)

			Text(
				airshipLocalized:
					"Sync your Trust List and enable auto-download from trusted devices."
			)
			.font(.subheadline)
			.foregroundStyle(AirShipTheme.textSecondary)
			.multilineTextAlignment(.center)
		}
		.padding(.vertical, 4)
	}

	private var modeSelector: some View {
		Picker(AirShipLocalization.string("Authentication Mode"), selection: modeBinding) {
			ForEach(AuthMode.allCases) { authMode in
				Text(authMode.title).tag(authMode)
			}
		}
		.pickerStyle(.segmented)
	}

	private var modeBinding: Binding<AuthMode> {
		Binding(
			get: { viewModel.mode },
			set: { updatedMode in viewModel.selectMode(updatedMode) }
		)
	}

	@ViewBuilder
	private var feedbackBannerIfPresent: some View {
		if let errorMessage = viewModel.errorMessage {
			feedbackCard(text: errorMessage, color: .red)
		} else if let statusMessage = viewModel.statusMessage {
			feedbackCard(text: statusMessage, color: AirShipTheme.accentCyan)
		}
	}

	private func feedbackCard(text: String, color: Color) -> some View {
		HStack {
			Text(text)
				.font(.caption)
				.foregroundStyle(color)
			Spacer()
			Button(AirShipLocalization.string("Dismiss")) { viewModel.dismissFeedback() }
				.font(.caption.weight(.semibold))
				.foregroundStyle(AirShipTheme.textSecondary)
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var credentialsCard: some View {
		VStack(spacing: 12) {
			if viewModel.isCreateAccountMode {
				usernameField
			}

			emailField
			passwordField

			if viewModel.isCreateAccountMode {
				confirmPasswordField
				PasswordRequirementsChecklistView(
					requirements: viewModel.passwordRequirements,
					passwordsMatch: viewModel.doPasswordsMatch
				)
				.padding(.top, 4)
			}

			submitButton
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var usernameField: some View {
		TextField(AirShipLocalization.string("Username"), text: $viewModel.usernameInput)
			.foregroundStyle(AirShipTheme.textPrimary)
			.autocorrectionDisabled()
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))
	}

	private var emailField: some View {
		TextField(AirShipLocalization.string("Email address"), text: $viewModel.emailInput)
			.foregroundStyle(AirShipTheme.textPrimary)
			.autocorrectionDisabled()
			#if os(iOS)
				.keyboardType(.emailAddress)
				.textInputAutocapitalization(.never)
			#endif
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))
	}

	private var passwordField: some View {
		SecureField(AirShipLocalization.string("Password"), text: $viewModel.passwordInput)
			.foregroundStyle(AirShipTheme.textPrimary)
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))
	}

	private var confirmPasswordField: some View {
		SecureField(
			AirShipLocalization.string("Confirm password"),
			text: $viewModel.confirmPasswordInput
		)
		.foregroundStyle(AirShipTheme.textPrimary)
		.padding(12)
		.glassEffect(.regular, in: .rect(cornerRadius: 12))
	}

	private var submitButton: some View {
		Button {
			Task { await viewModel.submit() }
		} label: {
			submitButtonLabel
		}
		.buttonStyle(.plain)
		.disabled(!viewModel.canSubmit)
		.opacity(viewModel.canSubmit ? 1.0 : 0.6)
		.animation(.easeInOut(duration: 0.2), value: viewModel.canSubmit)
		.padding(.top, 4)
	}

	private var submitButtonForeground: Color {
		viewModel.canSubmit ? AirShipTheme.onAccentForeground : AirShipTheme.textSecondary
	}

	private var submitButtonGlass: Glass {
		viewModel.canSubmit
			? .regular.tint(AirShipTheme.accentCyan).interactive()
			: .regular
	}

	private var submitButtonLabel: some View {
		HStack(spacing: 8) {
			if viewModel.isSubmitting {
				ProgressView()
					.tint(submitButtonForeground)
			}

			Text(viewModel.mode.submitButtonTitle)
				.font(.headline)
		}
		.foregroundStyle(submitButtonForeground)
		.frame(maxWidth: .infinity)
		.padding(.vertical, 12)
		.glassEffect(submitButtonGlass, in: .capsule)
	}

	@ViewBuilder
	private var forgotPasswordButtonIfNeeded: some View {
		if !viewModel.isCreateAccountMode {
			Button(AirShipLocalization.string("Forgot Password?")) {
				presentForgotPasswordSheet()
			}
			.font(.subheadline.weight(.medium))
			.foregroundStyle(AirShipTheme.accentCyan)
			.disabled(viewModel.isSubmitting)
		}
	}

	@ViewBuilder
	private var forgotPasswordSheetContent: some View {
		if let forgotPasswordViewModel {
			ForgotPasswordSheet(viewModel: forgotPasswordViewModel) {
				isForgotPasswordPresented = false
			}
		}
	}

	private func presentForgotPasswordSheet() {
		forgotPasswordViewModel = viewModel.makeForgotPasswordViewModel()
		isForgotPasswordPresented = true
	}

	private func closeSheet() {
		if let onDismiss {
			onDismiss()
		} else {
			dismiss()
		}
	}
}
