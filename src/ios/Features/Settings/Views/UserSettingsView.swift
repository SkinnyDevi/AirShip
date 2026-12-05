import SwiftUI

// -----------------------------------------------------------------------------
// 1. User Settings Sub-Screen
// -----------------------------------------------------------------------------

public struct UserSettingsView: View {
	@ObservedObject public var viewModel: UserSettingsViewModel

	@State private var isEmojiPickerPresented = false
	@State private var isDeleteConfirmationPresented = false

	public init(viewModel: UserSettingsViewModel) {
		self.viewModel = viewModel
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
		.sheet(isPresented: $isEmojiPickerPresented) {
			emojiPickerSheet
		}
		.confirmationDialog(
			"Delete Local Account?",
			isPresented: $isDeleteConfirmationPresented,
			titleVisibility: .visible
		) {
			deleteConfirmationActions
		} message: {
			Text("This clears your local username, email, and emoji and regenerates your device identity.")
		}
	}

	private var settingsScrollContent: some View {
		ScrollView {
			VStack(spacing: 16) {
				avatarHeaderCard
				feedbackBannerIfPresent
				usernameCard
				emailCard
				localStorageFootnote
				deleteAccountCard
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
			Text("Username")
				.font(.subheadline.weight(.semibold))
				.foregroundStyle(AirShipTheme.accentCyan)

			TextField("Username", text: $viewModel.usernameDraft)
				.foregroundStyle(AirShipTheme.textPrimary)
				.padding(12)
				.glassEffect(.regular, in: .rect(cornerRadius: 12))

			primaryActionButton(title: "Save Username") {
				Task { await viewModel.saveUsername() }
			}
		}
		.padding()
		.glassEffect(.regular, in: .rect(cornerRadius: AirShipTheme.cardCornerRadius))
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

	private var localStorageFootnote: some View {
		Text("Stored locally on this device. Cloud sync will connect here when Firebase is added.")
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
				.foregroundStyle(AirShipTheme.primaryDarkBackground)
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
		Button("Delete Local Account", role: .destructive) {
			Task { await viewModel.deleteAccount() }
		}
		Button("Cancel", role: .cancel) {}
	}
}
