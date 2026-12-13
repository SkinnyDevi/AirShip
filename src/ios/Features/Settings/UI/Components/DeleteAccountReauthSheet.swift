import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct DeleteAccountReauthSheet: View {
	@Binding public var passwordDraft: String
	public let isSubmitting: Bool
	public let errorMessage: String?
	public let onDismissError: (() -> Void)?
	public let onConfirmDelete: () -> Void
	public let onCancel: () -> Void

	public init(
		passwordDraft: Binding<String>,
		isSubmitting: Bool,
		errorMessage: String?,
		onDismissError: (() -> Void)? = nil,
		onConfirmDelete: @escaping () -> Void,
		onCancel: @escaping () -> Void
	) {
		self._passwordDraft = passwordDraft
		self.isSubmitting = isSubmitting
		self.errorMessage = errorMessage
		self.onDismissError = onDismissError
		self.onConfirmDelete = onConfirmDelete
		self.onCancel = onCancel
	}

	public var body: some View {
		NavigationStack {
			ZStack {
				AirShipTheme.primaryDarkBackground.ignoresSafeArea()
				sheetContent
			}
			.navigationTitle(AirShipLocalization.string("Confirm Deletion"))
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
				warningHeader
				errorBannerIfNeeded
				passwordConfirmationCard
			}
			.padding()
		}
	}

	private var warningHeader: some View {
		VStack(spacing: 8) {
			Image(systemName: "exclamationmark.triangle.fill")
				.font(.system(size: 38))
				.foregroundStyle(.red)

			Text(airshipLocalized: "Delete Cloud Account?")
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)

			Text(
				airshipLocalized:
					"Enter your current password to remove your cloud profile and reset your local device identity."
			)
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

	private var passwordConfirmationCard: some View {
		VStack(spacing: 14) {
			SecureField(AirShipLocalization.string("Current password"), text: $passwordDraft)
				.foregroundStyle(AirShipTheme.textPrimary)
				.padding(12)
				.glassEffect(.regular, in: .rect(cornerRadius: 12))

			deleteConfirmButton
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var deleteConfirmButton: some View {
		Button(role: .destructive, action: onConfirmDelete) {
			Text(
				isSubmitting
					? AirShipLocalization.string("Deleting...")
					: AirShipLocalization.string("Delete Account")
			)
				.font(.headline)
				.foregroundStyle(.white)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 12)
				.glassEffect(.regular.tint(.red).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.disabled(isSubmitting || passwordDraft.isEmpty)
		.opacity(isSubmitting || passwordDraft.isEmpty ? 0.6 : 1.0)
	}
}
