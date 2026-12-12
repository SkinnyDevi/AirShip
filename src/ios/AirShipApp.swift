import AirShipDesignSystem
import AirShipDomain
import FeatureAuth
import FeatureSettings
import FeatureTransfer
import FeatureTrustList
import SwiftUI

private func mapScenePhase(_ phase: ScenePhase) -> AppLifecyclePhase {
	switch phase {
	case .active:
		return .active
	case .background:
		return .background
	case .inactive:
		return .inactive
	@unknown default:
		return .inactive
	}
}

@main
public struct AirShipApp: App {
	@Environment(\.scenePhase) private var scenePhase

	private let container: AppContainer
	@StateObject private var homeViewModel: HomeViewModel
	@StateObject private var sendViewModel: SendViewModel
	@StateObject private var receiveViewModel: ReceiveViewModel
	@StateObject private var trustListViewModel: TrustListViewModel
	@StateObject private var settingsViewModel: SettingsViewModel
	@StateObject private var authSheetCoordinator: AuthSheetCoordinator

	@State private var activeTab: NavigationTab = .transfer

	public init() {
		let appContainer = AppContainer()
		self.container = appContainer
		_homeViewModel = StateObject(wrappedValue: appContainer.homeViewModel)
		_sendViewModel = StateObject(wrappedValue: appContainer.sendViewModel)
		_receiveViewModel = StateObject(wrappedValue: appContainer.receiveViewModel)
		_trustListViewModel = StateObject(wrappedValue: appContainer.trustListViewModel)
		_settingsViewModel = StateObject(wrappedValue: appContainer.settingsViewModel)
		_authSheetCoordinator = StateObject(wrappedValue: appContainer.authSheetCoordinator)
	}

	public var body: some Scene {
		WindowGroup {
			navigationTabView
				.environment(\.locale, AirShipLocalization.preferredLocale())
				.tint(AirShipTheme.accentCyan)
				.preferredColorScheme(settingsViewModel.selectedAppearanceMode.preferredColorScheme)
				.task {
					await container.startNetworkingAndListener()
				}
				.task {
					await receiveViewModel.startObservingAuthSession()
				}
				.task {
					await container.accountSessionCoordinator.startObservingAuthSession()
				}
				.task {
					await container.deviceRegistryCoordinator.startObservingAuthSession()
				}
				.task {
					await container.startTrustedContactsSync()
				}
				.onChange(of: scenePhase) { _, updatedPhase in
					let lifecyclePhase = mapScenePhase(updatedPhase)
					Task { await container.handleScenePhaseChange(lifecyclePhase) }
				}
				.onChange(of: receiveViewModel.screenState) { _, updatedState in
					if case .packageReceived = updatedState {
						activeTab = .transfer
						homeViewModel.selectedMode = .receive
					}
				}
		}
	}

	private var navigationTabView: some View {
		TabView(selection: $activeTab) {
			Tab(value: NavigationTab.transfer) {
				transferTabScreen
			} label: {
				tabLabel(for: .transfer)
			}
			Tab(value: NavigationTab.trustList) {
				TrustListView(viewModel: trustListViewModel) {
					authSheetCoordinator.present()
				}
			} label: {
				tabLabel(for: .trustList)
			}
			Tab(value: NavigationTab.settings) {
				SettingsView(viewModel: settingsViewModel) {
					authSheetCoordinator.present()
				}
			} label: {
				tabLabel(for: .settings)
			}
		}
		.sheet(isPresented: $authSheetCoordinator.isPresented) {
			AuthFlowSheetView(viewModel: authSheetCoordinator.authViewModel) {
				authSheetCoordinator.dismiss()
			}
		}
	}

	private func tabLabel(for tab: NavigationTab) -> some View {
		Label {
			Text(tab.localizedTitle)
		} icon: {
			tab.iconImage
		}
	}

	@ViewBuilder
	private var transferTabScreen: some View {
		NavigationStack {
			ZStack {
				AirShipTheme.primaryDarkBackground.ignoresSafeArea()

				VStack(spacing: 20) {
					SegmentedToggleView(selectedOption: $homeViewModel.selectedMode)
						.padding(.horizontal)

					if homeViewModel.selectedMode == .send {
						SendView(
							viewModel: sendViewModel,
							selectedMode: $homeViewModel.selectedMode,
							showsModeSwitcher: false
						)
					} else {
						ReceiveView(
							viewModel: receiveViewModel,
							selectedMode: $homeViewModel.selectedMode,
							showsModeSwitcher: false
						)
					}
				}
				.padding(.top)
			}
			#if os(iOS)
				.toolbar(.hidden, for: .navigationBar)
			#endif
		}
	}
}
