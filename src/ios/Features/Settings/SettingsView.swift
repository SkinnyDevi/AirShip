import SwiftUI

// -----------------------------------------------------------------------------
// 1. Redesigned Root Settings View
// -----------------------------------------------------------------------------

public struct SettingsView: View {
	@ObservedObject public var viewModel: SettingsViewModel
	@State private var isEmojiPickerPresented = false

	public init(viewModel: SettingsViewModel) {
		self.viewModel = viewModel
	}

	public var body: some View {
		NavigationStack {
			rootContent
				#if os(iOS)
					.toolbar(.hidden, for: .navigationBar)
				#endif
		}
		.task {
			await viewModel.loadUserProfile()
		}
		.task {
			await viewModel.startObservingNetworkStatus()
		}
		.onAppear {
			viewModel.refreshNetworkStatus()
		}
		.sheet(isPresented: $isEmojiPickerPresented) {
			emojiPickerSheet
		}
	}

	private var rootContent: some View {
		ZStack {
			AirShipTheme.primaryDarkBackground.ignoresSafeArea()

			VStack(spacing: 28) {
				headerTitle
				profileHeaderSection
				settingsNavigationList
				Spacer()
			}
			.padding(.top)
			.padding(.horizontal)
		}
	}

	private var headerTitle: some View {
		Text("Settings")
			.font(.title2.bold())
			.foregroundStyle(AirShipTheme.textPrimary)
	}

	private var profileHeaderSection: some View {
		VStack(spacing: 12) {
			ProfileEmojiAvatarView(emoji: viewModel.avatarEmoji) {
				isEmojiPickerPresented = true
			}

			Text(viewModel.displayUsername)
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)
		}
	}

	private var settingsNavigationList: some View {
		VStack(spacing: 14) {
			NavigationLink {
				UserSettingsView(viewModel: viewModel.userSettingsViewModel)
			} label: {
				SettingsNavigationRow(
					title: "User Settings",
					iconKind: .personWithGear
				)
			}
			.buttonStyle(.plain)

			NavigationLink {
				PermissionsView(
					viewModel: viewModel.permissionsViewModel,
					localNetworkViewModel: viewModel.localNetworkDiscoveryViewModel
				)
			} label: {
				SettingsNavigationRow(
					title: "Permissions",
					iconKind: .systemSymbol("checkmark.shield")
				)
			}
			.buttonStyle(.plain)

			AppearanceModeSelectorRow(viewModel: viewModel.appearanceViewModel)
		}
	}

	private var emojiPickerSheet: some View {
		EmojiAvatarPickerSheet(
			currentEmoji: viewModel.avatarEmoji,
			errorMessage: viewModel.userSettingsViewModel.errorMessage
		) { selectedEmoji in
			await viewModel.userSettingsViewModel.selectAvatarEmoji(selectedEmoji)
			return viewModel.userSettingsViewModel.errorMessage == nil
		}
	}
}
