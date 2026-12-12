import AirShipCloudFirebase
import AirShipCoreBridge
import AirShipDomain
import Combine
import FeatureAuth
import FeatureSettings
import FeatureTransfer
import FeatureTrustList
import Foundation

@MainActor
public final class AppContainer: ObservableObject {
	public let lifecycleCoordinator: AppLifecycleCoordinator
	public let accountSessionCoordinator: AccountSessionValidationCoordinator
	public let deviceRegistryCoordinator: AccountDeviceRegistryCoordinator
	public let trustedContactsCoordinator: TrustedContactsSyncCoordinator
	public let homeViewModel: HomeViewModel
	public let sendViewModel: SendViewModel
	public let receiveViewModel: ReceiveViewModel
	public let trustListViewModel: TrustListViewModel
	public let settingsViewModel: SettingsViewModel
	public let authSheetCoordinator: AuthSheetCoordinator

	public init() {
		FirebaseAppCheckConfigurator.configureAppCheckAndFirebase()

		let coreFacade = RustAirShipCoreFacade()
		let authAdapter = FirebaseAuthAdapter()
		let emailDomainValidator = DnsEmailDomainValidator()
		let cloudAccountStore = FirestoreUserAccountStore(
			authSessionProvider: authAdapter,
			sessionValidator: authAdapter,
			defaultUsernameProvider: { coreFacade.currentIdentity().displayAlias }
		)
		let sessionAccountStore = Self.makeSessionAccountStore(
			identityPort: coreFacade,
			cloudStore: cloudAccountStore,
			authAdapter: authAdapter
		)
		let firestoreDeviceRegistry = FirestoreDeviceRegistry(authSessionProvider: authAdapter)
		let deviceCoordinator = AccountDeviceRegistryCoordinator(
			identityPort: coreFacade,
			authSessionProvider: authAdapter,
			authSessionValidator: authAdapter,
			accountReader: sessionAccountStore,
			deviceRegistry: firestoreDeviceRegistry
		)
		let contactsCoordinator = TrustedContactsSyncCoordinator(
			identityPort: coreFacade,
			peerDirectoryPort: coreFacade,
			authSessionProvider: authAdapter,
			trustedContactsStore: FirestoreTrustedContactsStore()
		)
		let sessionValidationCoordinator = AccountSessionValidationCoordinator(
			authSessionProvider: authAdapter,
			sessionValidator: authAdapter,
			accountDocumentObserver: cloudAccountStore
		)

		self.lifecycleCoordinator = AppLifecycleCoordinator(
			networkTransportPort: coreFacade,
			authSessionValidator: authAdapter
		)
		self.accountSessionCoordinator = sessionValidationCoordinator
		self.deviceRegistryCoordinator = deviceCoordinator
		self.trustedContactsCoordinator = contactsCoordinator
		self.homeViewModel = HomeViewModel(identityPort: coreFacade)
		self.sendViewModel = SendViewModel(
			peerDirectoryPort: coreFacade,
			packageSenderPort: coreFacade,
			networkTransportPort: coreFacade,
			ownDeviceProvider: deviceCoordinator
		)
		self.receiveViewModel = Self.makeReceiveViewModel(
			coreFacade: coreFacade,
			authAdapter: authAdapter,
			accountReader: sessionAccountStore,
			deviceCoordinator: deviceCoordinator
		)
		self.trustListViewModel = Self.makeTrustListViewModel(
			coreFacade: coreFacade,
			authAdapter: authAdapter,
			peerDirectoryLookup: firestoreDeviceRegistry,
			deviceCoordinator: deviceCoordinator,
			contactsCoordinator: contactsCoordinator
		)
		self.settingsViewModel = Self.makeSettingsViewModel(
			coreFacade: coreFacade,
			accountStore: sessionAccountStore,
			authAdapter: authAdapter,
			emailDomainValidator: emailDomainValidator,
			deviceCoordinator: deviceCoordinator,
			contactsCoordinator: contactsCoordinator
		)
		self.authSheetCoordinator = AuthSheetCoordinator(
			authService: authAdapter,
			emailDomainValidator: emailDomainValidator
		)
	}

	public func startNetworkingAndListener() async {
		await lifecycleCoordinator.start()
		settingsViewModel.refreshNetworkStatus()
		await receiveViewModel.startListeningForIncomingPackages()
	}

	public func startTrustedContactsSync() async {
		let trustModel = trustListViewModel
		await trustedContactsCoordinator.setOnContactsReconciled {
			await trustModel.loadPeers()
		}

		await trustedContactsCoordinator.startObservingAuthSession()
	}

	public func handleScenePhaseChange(_ phase: AppLifecyclePhase) async {
		await lifecycleCoordinator.handlePhaseChange(phase)
		settingsViewModel.refreshNetworkStatus()
	}

	private static func makeSessionAccountStore(
		identityPort: any LocalIdentityPort,
		cloudStore: FirestoreUserAccountStore,
		authAdapter: FirebaseAuthAdapter
	) -> SessionAwareUserProfileRepository {
		let localStore = LocalUserProfileStore {
			identityPort.currentIdentity().displayAlias
		}
		return SessionAwareUserProfileRepository(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authAdapter
		)
	}

	private static func makeReceiveViewModel(
		coreFacade: RustAirShipCoreFacade,
		authAdapter: FirebaseAuthAdapter,
		accountReader: any UserAccountReading,
		deviceCoordinator: AccountDeviceRegistryCoordinator
	) -> ReceiveViewModel {
		let evaluateUseCase = EvaluateIncomingPackageUseCase(
			authSessionProvider: authAdapter,
			peerDirectoryPort: coreFacade,
			ownAccountDeviceProvider: deviceCoordinator
		)
		return ReceiveViewModel(
			identityPort: coreFacade,
			peerDirectoryPort: coreFacade,
			packageReceiverPort: coreFacade,
			networkTransportPort: coreFacade,
			authSessionProvider: authAdapter,
			accountReader: accountReader,
			ownDeviceProvider: deviceCoordinator,
			evaluateIncomingPackageUseCase: evaluateUseCase,
			hapticFeedbackPlayer: SystemHapticFeedbackPlayer()
		)
	}

	private static func makeTrustListViewModel(
		coreFacade: RustAirShipCoreFacade,
		authAdapter: FirebaseAuthAdapter,
		peerDirectoryLookup: any PeerDirectoryLookingUp,
		deviceCoordinator: AccountDeviceRegistryCoordinator,
		contactsCoordinator: TrustedContactsSyncCoordinator
	) -> TrustListViewModel {
		let resolveAndAddUseCase = ResolveAndAddPeerUseCase(
			identityPort: coreFacade,
			peerDirectoryPort: coreFacade,
			peerDirectoryLookup: peerDirectoryLookup,
			trustedContactsCoordinator: contactsCoordinator
		)
		return TrustListViewModel(
			identityPort: coreFacade,
			peerDirectoryPort: coreFacade,
			networkTransportPort: coreFacade,
			authSessionProvider: authAdapter,
			peerDirectoryLookup: peerDirectoryLookup,
			ownAccountDeviceProvider: deviceCoordinator,
			trustedContactsCoordinator: contactsCoordinator,
			resolveAndAddPeerUseCase: resolveAndAddUseCase
		)
	}

	private static func makeSettingsViewModel(
		coreFacade: RustAirShipCoreFacade,
		accountStore: any UserAccountStoring,
		authAdapter: FirebaseAuthAdapter,
		emailDomainValidator: any EmailDomainValidating,
		deviceCoordinator: AccountDeviceRegistryCoordinator,
		contactsCoordinator: TrustedContactsSyncCoordinator
	) -> SettingsViewModel {
		let updateProfileUseCase = UpdateUserProfileUseCase(
			accountStore: accountStore,
			identityPort: coreFacade,
			deviceSessionManager: deviceCoordinator
		)
		let signOutUseCase = SignOutUseCase(
			peerDirectoryPort: coreFacade,
			authService: authAdapter,
			deviceSessionManager: deviceCoordinator,
			trustedContactsManager: contactsCoordinator
		)
		let deleteAccountUseCase = DeleteAccountUseCase(
			identityPort: coreFacade,
			peerDirectoryPort: coreFacade,
			accountStore: accountStore,
			authService: authAdapter,
			deviceSessionManager: deviceCoordinator,
			trustedContactsManager: contactsCoordinator
		)

		return SettingsViewModel(
			identityPort: coreFacade,
			networkTransportPort: coreFacade,
			peerDirectoryPort: coreFacade,
			accountStore: accountStore,
			authSessionProvider: authAdapter,
			authService: authAdapter,
			emailDomainValidator: emailDomainValidator,
			deviceSessionManager: deviceCoordinator,
			trustedContactsManager: contactsCoordinator,
			updateUserProfileUseCase: updateProfileUseCase,
			signOutUseCase: signOutUseCase,
			deleteAccountUseCase: deleteAccountUseCase
		)
	}
}
