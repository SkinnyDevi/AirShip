import AirShipDomain
import AirShipDesignSystem
import SwiftUI

public struct UserSettingsView: View {
	@ObservedObject public var viewModel: UserSettingsViewModel
	private let onRequestSignIn: () -> Void

	@State private var isEmojiPickerPresented = false
	@State private var isResetPasswordPresented = false
	@State private var isDeleteReauthPresented = false

	public init(
		viewModel: UserSettingsViewModel,
		onRequestSignIn: @escaping () -> Void = {}
	) {
		self.viewModel = viewModel
		self.onRequestSignIn = onRequestSignIn
	}

	public var body: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()
			settingsScrollContent
		}
		.navigationTitle(AirShipLocalization.string("User Settings"))
		#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
		#endif
		.task { await viewModel.loadProfile() }
		.task { await viewModel.startObservingAuthSession() }
		.sheet(isPresented: $isEmojiPickerPresented) { emojiPickerSheet }
		.sheet(isPresented: $isResetPasswordPresented) { resetPasswordSheet }
		.sheet(isPresented: $isDeleteReauthPresented) { deleteReauthSheet }
		.onChange(of: viewModel.didChangePassword) { _, didChange in
			if didChange {
				isResetPasswordPresented = false
			}
		}
		.onChange(of: viewModel.didDeleteAccount) { _, didDelete in
			if didDelete {
				isDeleteReauthPresented = false
			}
		}
		.onChange(of: viewModel.isAuthenticated) { _, isAuthenticated in
			if !isAuthenticated {
				isResetPasswordPresented = false
				isDeleteReauthPresented = false
			}
		}
	}

	private var settingsScrollContent: some View {
		ScrollView {
			VStack(spacing: 16) {
				avatarHeaderCard
				feedbackBannerIfPresent
				usernameCard
				deviceNameCard
				accountManagementSection
			}
			.padding()
		}
	}

	private var avatarHeaderCard: some View {
		VStack(spacing: 10) {
			ProfileEmojiAvatarView(emoji: viewModel.profile.avatarEmoji) {
				isEmojiPickerPresented = true
			}
			Text(viewModel.profile.username)
				.font(.headline)
				.foregroundStyle(AirShipTheme.textPrimary)
			signedInEmailLabelIfPresent
			Text(airshipLocalized: "Tap emoji to customize")
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 16)
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	@ViewBuilder
	private var signedInEmailLabelIfPresent: some View {
		if viewModel.showsCloudAccountControls, !viewModel.activeAccountEmail.isEmpty {
			Text(viewModel.activeAccountEmail)
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
		}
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
			Button(AirShipLocalization.string("Dismiss")) {
				viewModel.dismissFeedback()
			}
			.font(.caption.weight(.semibold))
			.foregroundStyle(AirShipTheme.textSecondary)
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var usernameCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text(viewModel.aliasSectionTitle)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			TextField(viewModel.aliasSectionTitle, text: $viewModel.usernameDraft)
				.foregroundStyle(AirShipTheme.textPrimary)
				.padding(12)
				.glassEffect(.regular, in: .rect(cornerRadius: 12))

			primaryActionButton(title: viewModel.aliasSaveButtonTitle) {
				Task { await viewModel.saveUsername() }
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var deviceNameCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text(UserSettingsDisplayCopy.deviceNameSectionTitle)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			TextField(
				AirShipLocalization.string("e.g. Felix's iPhone"),
				text: $viewModel.deviceNameDraft
			)
			.foregroundStyle(AirShipTheme.textPrimary)
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))

			Text(UserSettingsDisplayCopy.deviceNameFootnote)
				.font(.caption2)
				.foregroundStyle(AirShipTheme.textSecondary)

			primaryActionButton(title: UserSettingsDisplayCopy.deviceNameSaveButtonTitle) {
				Task { await viewModel.saveDeviceName() }
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	@ViewBuilder
	private var accountManagementSection: some View {
		if viewModel.showsCloudAccountControls {
			accountActionsCard
			accountModeFootnote
			deleteAccountCard
		} else {
			SettingsGuestAccountCard(onRequestSignIn: onRequestSignIn)
			accountModeFootnote
		}
	}

	private var accountActionsCard: some View {
		VStack(spacing: 12) {
			secondaryActionButton(
				title: AirShipLocalization.string("Reset Password"),
				tint: AirShipTheme.accentCyan
			) {
				viewModel.preparePasswordResetSheet()
				isResetPasswordPresented = true
			}
			secondaryActionButton(
				title: AirShipLocalization.string("Sign Out"),
				tint: AirShipTheme.textPrimary
			) {
				Task { await viewModel.signOut() }
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var accountModeFootnote: some View {
		Text(viewModel.accountModeFootnote)
			.font(.caption)
			.foregroundStyle(AirShipTheme.textSecondary)
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, 4)
	}

	private var deleteAccountCard: some View {
		Button(role: .destructive) {
			viewModel.deleteReauthPasswordDraft = ""
			viewModel.dismissFeedback()
			isDeleteReauthPresented = true
		} label: {
			Text(airshipLocalized: "Delete Account")
				.font(.headline)
				.foregroundStyle(.red)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 14)
				.glassEffect(.regular.interactive(), in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
		}
		.buttonStyle(.plain)
		.disabled(viewModel.isSaving)
	}

	private func primaryActionButton(title: String, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.onAccentForeground)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 12)
				.glassEffect(.regular.tint(AirShipTheme.accentCyan).interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.disabled(viewModel.isSaving)
	}

	private func secondaryActionButton(
		title: String,
		tint: Color,
		action: @escaping () -> Void
	) -> some View {
		Button(action: action) {
			Text(title)
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(tint)
				.frame(maxWidth: .infinity)
				.padding(.vertical, 12)
				.glassEffect(.regular.interactive(), in: .capsule)
		}
		.buttonStyle(.plain)
		.disabled(viewModel.isSaving)
	}

	private var emojiPickerSheet: some View {
		EmojiAvatarPickerSheet(
			currentEmoji: viewModel.profile.avatarEmoji,
			errorMessage: viewModel.errorMessage
		) { selectedEmoji in
			await viewModel.selectAvatarEmoji(selectedEmoji)
			return viewModel.errorMessage == nil
		}
	}

	private var resetPasswordSheet: some View {
		ResetPasswordSheet(
			currentPasswordDraft: $viewModel.currentPasswordDraft,
			newPasswordDraft: $viewModel.newPasswordDraft,
			confirmNewPasswordDraft: $viewModel.confirmNewPasswordDraft,
			requirements: viewModel.newPasswordRequirements,
			passwordsMatch: viewModel.doNewPasswordsMatch,
			isSubmitting: viewModel.isSaving,
			canSubmit: viewModel.canSubmitPasswordChange,
			errorMessage: viewModel.errorMessage,
			onConfirmReset: {
				Task { await viewModel.confirmPasswordChange() }
			},
			onSendResetEmail: {
				isResetPasswordPresented = false
				Task { await viewModel.sendPasswordReset() }
			},
			onCancel: {
				viewModel.preparePasswordResetSheet()
				isResetPasswordPresented = false
			}
		)
	}

	private var deleteReauthSheet: some View {
		DeleteAccountReauthSheet(
			passwordDraft: $viewModel.deleteReauthPasswordDraft,
			isSubmitting: viewModel.isSaving,
			errorMessage: viewModel.errorMessage,
			onConfirmDelete: {
				Task { await viewModel.confirmDeleteAccount() }
			},
			onCancel: {
				viewModel.deleteReauthPasswordDraft = ""
				isDeleteReauthPresented = false
			}
		)
	}
}
