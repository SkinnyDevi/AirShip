import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct ForgotPasswordSheet: View {
	@Environment(\.dismiss) private var dismiss
	@ObservedObject public var viewModel: ForgotPasswordViewModel
	private let onDismiss: (() -> Void)?

	public init(
		viewModel: ForgotPasswordViewModel,
		onDismiss: (() -> Void)? = nil
	) {
		self.viewModel = viewModel
		self.onDismiss = onDismiss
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
					Button(AirShipLocalization.string("Close")) { closeSheet() }
						.foregroundStyle(AirShipTheme.accentCyan)
				}
			}
		}
	}

	private var sheetContent: some View {
		ScrollView(showsIndicators: false) {
			VStack(spacing: 18) {
				headerSection
				feedbackBannerIfPresent
				emailFormCard
			}
			.padding()
		}
	}

	private var headerSection: some View {
		VStack(spacing: 8) {
			Image(systemName: "envelope.badge.shield.half.filled")
				.font(.system(size: 38))
				.foregroundStyle(AirShipTheme.accentCyan)

			Text(airshipLocalized: "Forgot Password?")
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)

			Text(
				airshipLocalized:
					"Enter your account email address and we'll send you a link to reset your password."
			)
			.font(.subheadline)
			.foregroundStyle(AirShipTheme.textSecondary)
			.multilineTextAlignment(.center)
		}
		.padding(.vertical, 4)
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

	private var emailFormCard: some View {
		VStack(spacing: 12) {
			emailField
			submitButton
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var isPrimaryActionEnabled: Bool {
		viewModel.didSendResetEmail || viewModel.canSubmit
	}

	private var primaryButtonTint: Color {
		viewModel.didSendResetEmail ? .green : AirShipTheme.accentCyan
	}

	private var primaryButtonForeground: Color {
		viewModel.didSendResetEmail ? .white : AirShipTheme.onAccentForeground
	}

	private var primaryButtonTitle: String {
		if viewModel.didSendResetEmail {
			return AirShipLocalization.string("Close")
		}
		return viewModel.isSubmitting
			? AirShipLocalization.string("Sending...")
			: AirShipLocalization.string("Send Reset Email")
	}

	private var emailField: some View {
		TextField(AirShipLocalization.string("Email address"), text: $viewModel.emailInput)
			.foregroundStyle(AirShipTheme.textPrimary)
			.autocorrectionDisabled()
			#if os(iOS)
				.keyboardType(.emailAddress)
				.textInputAutocapitalization(.never)
			#endif
			.disabled(viewModel.isSubmitting || viewModel.didSendResetEmail)
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))
	}

	private var submitButton: some View {
		Button(action: handlePrimaryButtonTap) {
			submitButtonLabel
		}
		.buttonStyle(.plain)
		.disabled(!isPrimaryActionEnabled)
		.opacity(isPrimaryActionEnabled ? 1.0 : 0.6)
		.padding(.top, 4)
		.animation(.easeInOut(duration: 0.2), value: viewModel.didSendResetEmail)
	}

	private var submitButtonLabel: some View {
		HStack(spacing: 8) {
			if viewModel.isSubmitting {
				ProgressView()
					.tint(primaryButtonForeground)
			} else if viewModel.didSendResetEmail {
				Image(systemName: "checkmark.circle.fill")
			}

			Text(primaryButtonTitle)
				.font(.headline)
		}
		.foregroundStyle(primaryButtonForeground)
		.frame(maxWidth: .infinity)
		.padding(.vertical, 12)
		.glassEffect(.regular.tint(primaryButtonTint).interactive(), in: .capsule)
	}

	private func handlePrimaryButtonTap() {
		if viewModel.didSendResetEmail {
			closeSheet()
			return
		}
		Task { await viewModel.sendResetEmail() }
	}

	private func closeSheet() {
		if let onDismiss {
			onDismiss()
		} else {
			dismiss()
		}
	}
}
