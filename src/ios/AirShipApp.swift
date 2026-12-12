import AirShipKit
import SwiftUI

@main
public struct AirShipApp: App {
	@Environment(\.scenePhase) private var scenePhase

	private let networkTransportPort: any NetworkTransportPort
	private let deviceRegistryCoordinator: AccountDeviceRegistryCoordinator
	private let trustedContactsCoordinator: TrustedContactsSyncCoordinator
	@StateObject private var homeViewModel: HomeViewModel
	@StateObject private var sendViewModel: SendViewModel
	@StateObject private var receiveViewModel: ReceiveViewModel
	@StateObject private var trustListViewModel: TrustListViewModel
	@StateObject private var settingsViewModel: SettingsViewModel
	@StateObject private var authSheetCoordinator: AuthSheetCoordinator

	@State private var activeTab: NavigationTab = .transfer

	public init() {
		FirebaseAppCheckConfigurator.configureAppCheckAndFirebase()

		let bridge = RustAirShipCoreBridge()
		self.networkTransportPort = bridge
		let authAdapter = FirebaseAuthAdapter()
		let emailDomainValidator = DnsEmailDomainValidator()
		let localAccountStore = LocalUserAccountStore {
			bridge.currentIdentity().displayAlias
		}
		let cloudAccountStore = FirestoreUserAccountStore(
			authSessionProvider: authAdapter,
			defaultUsernameProvider: { bridge.currentIdentity().displayAlias }
		)
		let sessionAccountStore = SessionAwareUserAccountStore(
			localStore: localAccountStore,
			cloudStore: cloudAccountStore,
			authSessionProvider: authAdapter
		)
		let firestoreDeviceRegistry = FirestoreDeviceRegistry(authSessionProvider: authAdapter)
		let deviceCoordinator = AccountDeviceRegistryCoordinator(
			identityPort: bridge,
			authSessionProvider: authAdapter,
			accountReader: sessionAccountStore,
			deviceRegistry: firestoreDeviceRegistry
		)
		self.deviceRegistryCoordinator = deviceCoordinator

		let trustedContactsStore = FirestoreTrustedContactsStore()
		let contactsCoordinator = TrustedContactsSyncCoordinator(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authAdapter,
			trustedContactsStore: trustedContactsStore
		)
		self.trustedContactsCoordinator = contactsCoordinator

		let homeModel = HomeViewModel(identityPort: bridge)
		let sendModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			ownDeviceProvider: deviceCoordinator
		)
		let receiveModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authAdapter,
			accountReader: sessionAccountStore,
			ownDeviceProvider: deviceCoordinator,
			hapticFeedbackPlayer: SystemHapticFeedbackPlayer()
		)
		let trustModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authAdapter,
			peerDirectoryLookup: firestoreDeviceRegistry,
			ownAccountDeviceProvider: deviceCoordinator,
			trustedContactsCoordinator: contactsCoordinator
		)
		let settingsModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: sessionAccountStore,
			authSessionProvider: authAdapter,
			authService: authAdapter,
			emailDomainValidator: emailDomainValidator,
			onBeforeSignOut: {
				await deviceCoordinator.unregisterCurrentDeviceAndClear()
				await contactsCoordinator.revokeLocalSavedPeers()
			},
			onBeforeAccountDeletion: {
				try await contactsCoordinator.deleteAllContactsForAccount()
				try await deviceCoordinator.deleteAllAccountDevicesAndClear()
			},
			onDeviceSyncNeeded: {
				Task { await deviceCoordinator.syncCurrentDeviceIfSignedIn() }
			}
		) {
			homeModel.refreshIdentity()
			receiveModel.refreshIdentity()
			trustModel.refreshIdentity()
		}
		let authCoordinator = AuthSheetCoordinator(
			authService: authAdapter,
			emailDomainValidator: emailDomainValidator
		)

		_homeViewModel = StateObject(wrappedValue: homeModel)
		_sendViewModel = StateObject(wrappedValue: sendModel)
		_receiveViewModel = StateObject(wrappedValue: receiveModel)
		_trustListViewModel = StateObject(wrappedValue: trustModel)
		_settingsViewModel = StateObject(wrappedValue: settingsModel)
		_authSheetCoordinator = StateObject(wrappedValue: authCoordinator)
	}

	public var body: some Scene {
		WindowGroup {
			navigationTabView
				.environment(\.locale, AirShipLocalization.preferredLocale())
				.tint(AirShipTheme.accentCyan)
				.preferredColorScheme(settingsViewModel.preferredColorScheme)
				.task {
					await startNetworkingAndListener()
				}
				.task {
					await receiveViewModel.startObservingAuthSession()
				}
				.task {
					await deviceRegistryCoordinator.startObservingAuthSession()
				}
				.task {
					let trustModel = trustListViewModel
					await trustedContactsCoordinator.setOnContactsReconciled {
						await trustModel.loadPeers()
					}

					await trustedContactsCoordinator.startObservingAuthSession()
				}
				.onChange(of: scenePhase) { _, updatedPhase in
					handleScenePhaseChange(updatedPhase)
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

	private func startNetworkingAndListener() async {
		try? await networkTransportPort.start()
		settingsViewModel.refreshNetworkStatus()
		await receiveViewModel.startListeningForIncomingPackages()
	}

	private func handleScenePhaseChange(_ phase: ScenePhase) {
		#if os(iOS)
			if phase == .background {
				Task {
					try? await networkTransportPort.stop()
					settingsViewModel.refreshNetworkStatus()
				}
				return
			}
		#endif

		guard phase == .active else { return }
		Task {
			try? await networkTransportPort.handleAppForegrounded()
			settingsViewModel.refreshNetworkStatus()
		}
	}
}
