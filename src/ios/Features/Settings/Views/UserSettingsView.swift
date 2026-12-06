import SwiftUI

public struct UserSettingsView: View {
	@ObservedObject public var viewModel: UserSettingsViewModel
	private let onRequestSignIn: () -> Void

	@State private var isEmojiPickerPresented = false
	@State private var isDeleteConfirmationPresented = false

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
		.navigationTitle("User Settings")
		#if os(iOS)
			.navigationBarTitleDisplayMode(.inline)
		#endif
		.task {
			await viewModel.loadProfile()
		}
		.task {
			await viewModel.startObservingAuthSession()
		}
		.sheet(isPresented: $isEmojiPickerPresented) {
			emojiPickerSheet
		}
		.confirmationDialog(
			"Delete Cloud Account?",
			isPresented: $isDeleteConfirmationPresented,
			titleVisibility: .visible
		) {
			deleteConfirmationActions
		} message: {
			Text("This removes your cloud profile and resets your device identity.")
		}
	}

	private var settingsScrollContent: some View {
		ScrollView {
			VStack(spacing: 16) {
				avatarHeaderCard
				feedbackBannerIfPresent
				usernameCard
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
			Text("Tap emoji to customize")
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
		}
		.frame(maxWidth: .infinity)
		.padding(.vertical, 16)
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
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
			Button("Dismiss") {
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

	@ViewBuilder
	private var accountManagementSection: some View {
		if viewModel.showsCloudAccountControls {
			emailCard
			accountModeFootnote
			deleteAccountCard
		} else {
			SettingsGuestAccountCard(onRequestSignIn: onRequestSignIn)
			accountModeFootnote
		}
	}

	private var emailCard: some View {
		VStack(alignment: .leading, spacing: 10) {
			Text("Email")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			emailTextField

			primaryActionButton(title: "Save Email") {
				Task { await viewModel.saveEmail() }
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
	}

	private var emailTextField: some View {
		TextField("Email address", text: $viewModel.emailDraft)
			.foregroundStyle(AirShipTheme.textPrimary)
			.autocorrectionDisabled()
			#if os(iOS)
				.keyboardType(.emailAddress)
				.textInputAutocapitalization(.never)
			#endif
			.padding(12)
			.glassEffect(.regular, in: .rect(cornerRadius: 12))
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
			isDeleteConfirmationPresented = true
		} label: {
			Text("Delete Account")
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

	private var emojiPickerSheet: some View {
		EmojiAvatarPickerSheet(
			currentEmoji: viewModel.profile.avatarEmoji,
			errorMessage: viewModel.errorMessage
		) { selectedEmoji in
			await viewModel.selectAvatarEmoji(selectedEmoji)
			return viewModel.errorMessage == nil
		}
	}

	@ViewBuilder
	private var deleteConfirmationActions: some View {
		Button("Delete Cloud Account", role: .destructive) {
			Task { await viewModel.deleteAccount() }
		}
		Button("Cancel", role: .cancel) {}
	}
}
