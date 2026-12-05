import SwiftUI

// -----------------------------------------------------------------------------
// 1. App Version Formatting Helpers
// -----------------------------------------------------------------------------

private enum AppVersionDisplayDefaults {
	static let fallbackShortVersion = "1.0.0"
	static let shortVersionKey = "CFBundleShortVersionString"
	static let buildNumberKey = "CFBundleVersion"
}

private func normalizedBundleValue(_ rawValue: Any?) -> String? {
	guard let stringValue = rawValue as? String else { return nil }
	let trimmedValue = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmedValue.isEmpty ? nil : trimmedValue
}

public func formattedAppVersionDescription(from infoDictionary: [String: Any]?) -> String {
	let shortVersion = normalizedBundleValue(infoDictionary?[AppVersionDisplayDefaults.shortVersionKey])
		?? AppVersionDisplayDefaults.fallbackShortVersion
	guard let buildNumber = normalizedBundleValue(infoDictionary?[AppVersionDisplayDefaults.buildNumberKey]) else {
		return "AirShip v\(shortVersion)"
	}
	return "AirShip v\(shortVersion) (\(buildNumber))"
}

// -----------------------------------------------------------------------------
// 2. Redesigned Root Settings View
// -----------------------------------------------------------------------------

public struct SettingsView: View {
	@ObservedObject public var viewModel: SettingsViewModel
	private let appVersionDescription: String
	@State private var isEmojiPickerPresented = false

	public init(
		viewModel: SettingsViewModel,
		appVersionDescription: String = formattedAppVersionDescription(from: Bundle.main.infoDictionary)
	) {
		self.viewModel = viewModel
		self.appVersionDescription = appVersionDescription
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
				Spacer(minLength: 0)
				appVersionFooter
			}
			.padding(.top)
			.padding(.horizontal)
		}
	}

	private var appVersionFooter: some View {
		Text(appVersionDescription)
			.font(.footnote)
			.foregroundStyle(AirShipTheme.textSecondary)
			.padding(.bottom, 12)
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
		VStack(spacing: 24) {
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
