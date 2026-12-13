import AirShipDomain
import AirShipDesignSystem
import SwiftUI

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
	let shortVersion =
		normalizedBundleValue(infoDictionary?[AppVersionDisplayDefaults.shortVersionKey])
		?? AppVersionDisplayDefaults.fallbackShortVersion
	guard
		let buildNumber = normalizedBundleValue(
			infoDictionary?[AppVersionDisplayDefaults.buildNumberKey])
	else {
		return "AirShip v\(shortVersion)"
	}

	return "AirShip v\(shortVersion) (\(buildNumber))"
}

public struct SettingsView: View {
	@ObservedObject public var viewModel: SettingsViewModel
	private let appVersionDescription: String
	private let onRequestSignIn: () -> Void
	@State private var isEmojiPickerPresented = false

	public init(
		viewModel: SettingsViewModel,
		appVersionDescription: String = formattedAppVersionDescription(
			from: Bundle.main.infoDictionary),
		onRequestSignIn: @escaping () -> Void = {}
	) {
		self.viewModel = viewModel
		self.appVersionDescription = appVersionDescription
		self.onRequestSignIn = onRequestSignIn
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
			await viewModel.startObservingAuthSession()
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

			ScrollView(showsIndicators: false) {
				VStack(spacing: 24) {
					headerTitle
					profileHeaderSection
					guestAccountCardIfNeeded
					settingsNavigationList
					appVersionFooter
				}
				.padding(.top)
				.padding(.horizontal)
			}
		}
	}

	private var appVersionFooter: some View {
		Text(appVersionDescription)
			.font(.footnote)
			.foregroundStyle(AirShipTheme.textSecondary)
			.padding(.top, 8)
			.padding(.bottom, 12)
	}

	private var headerTitle: some View {
		Text(airshipLocalized: "Settings")
			.font(.title2.bold())
			.foregroundStyle(AirShipTheme.textPrimary)
	}

	private var profileHeaderSection: some View {
		VStack(spacing: 10) {
			ProfileEmojiAvatarView(emoji: viewModel.avatarEmoji) {
				isEmojiPickerPresented = true
			}

			Text(viewModel.displayUsername)
				.font(.title3.weight(.semibold))
				.foregroundStyle(AirShipTheme.textPrimary)

			accountStatusBadge
		}
	}

	@ViewBuilder
	private var accountStatusBadge: some View {
		if viewModel.isAuthenticated {
			Text(viewModel.accountStatusSubtitle)
				.font(.caption)
				.foregroundStyle(AirShipTheme.textSecondary)
		} else {
			Text(viewModel.accountStatusSubtitle)
				.font(.caption.weight(.medium))
				.foregroundStyle(AirShipTheme.textSecondary)
				.padding(.horizontal, 12)
				.padding(.vertical, 5)
				.glassEffect(.regular, in: .capsule)
		}
	}

	@ViewBuilder
	private var guestAccountCardIfNeeded: some View {
		if viewModel.showsGuestSignInPrompt {
			SettingsGuestAccountCard(onRequestSignIn: onRequestSignIn)
		}
	}

	private var settingsNavigationList: some View {
		VStack(spacing: 20) {
			userSettingsNavigationLink
			permissionsNavigationLink
			AppearanceModeSelectorRow(viewModel: viewModel.appearanceViewModel)
		}
	}

	private var userSettingsNavigationLink: some View {
		NavigationLink {
			UserSettingsView(
				viewModel: viewModel.userSettingsViewModel,
				onRequestSignIn: onRequestSignIn
			)
		} label: {
			SettingsNavigationRow(
				title: AirShipLocalization.string("User Settings"),
				iconKind: .personWithGear
			)
		}
		.buttonStyle(.plain)
	}

	private var permissionsNavigationLink: some View {
		NavigationLink {
			PermissionsView(
				viewModel: viewModel.permissionsViewModel,
				localNetworkViewModel: viewModel.localNetworkDiscoveryViewModel
			)
		} label: {
			SettingsNavigationRow(
				title: AirShipLocalization.string("Permissions"),
				iconKind: .systemSymbol("checkmark.shield")
			)
		}
		.buttonStyle(.plain)
	}

	private var emojiPickerSheet: some View {
		EmojiAvatarPickerSheet(
			currentEmoji: viewModel.avatarEmoji,
			errorMessage: viewModel.userSettingsViewModel.errorMessage,
			onDismissError: { viewModel.userSettingsViewModel.dismissFeedback() }
		) { selectedEmoji in
			await viewModel.userSettingsViewModel.selectAvatarEmoji(selectedEmoji)
			return viewModel.userSettingsViewModel.errorMessage == nil
		}
	}
}
