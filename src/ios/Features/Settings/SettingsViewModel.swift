import Combine
import Foundation
import SwiftUI
import Synchronization

public enum SettingsAccountDisplayDefaults {
	public static var guestModeSubtitle: String {
		AirShipLocalization.string("Guest Mode · Offline Only")
	}
	public static var signedInFallbackSubtitle: String {
		AirShipLocalization.string("Signed In")
	}
}

private func resolvedAccountSubtitle(for session: AuthSessionState) -> String {
	switch session {
	case .signedOut:
		return SettingsAccountDisplayDefaults.guestModeSubtitle
	case .signedIn(let account):
		let trimmedEmail = account.email.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmedEmail.isEmpty
			? SettingsAccountDisplayDefaults.signedInFallbackSubtitle : trimmedEmail
	}
}

private func resolvedFallbackNetworkState(from statusDescription: String) -> NetworkInterfaceState {
	switch statusDescription {
	case NetworkInterfaceState.active.statusDescription:
		return .active
	case NetworkInterfaceState.waitingForPermission.statusDescription:
		return .waitingForPermission
	case NetworkInterfaceState.stopped.statusDescription:
		return .stopped
	default:
		return .starting
	}
}

private final class NetworkInterfaceStateSnapshot: Sendable {
	private let storage: Mutex<NetworkInterfaceState>

	init(initialState: NetworkInterfaceState) {
		self.storage = Mutex(initialState)
	}

	func read() -> NetworkInterfaceState {
		storage.withLock { $0 }
	}

	func write(_ updatedState: NetworkInterfaceState) {
		storage.withLock { $0 = updatedState }
	}
}

@MainActor
public final class SettingsViewModel: ObservableObject {
	@Published public private(set) var displayUsername: String
	@Published public private(set) var avatarEmoji: String
	@Published public private(set) var selectedAppearanceMode: AppearanceMode
	@Published public var deviceAlias: String
	@Published public var downloadDestinationPath: String
	@Published public private(set) var networkInterfaceState: NetworkInterfaceState
	@Published public private(set) var networkStatusDescription: String
	@Published public private(set) var certificateFingerprint: String
	@Published public private(set) var statusBannerMessage: String?
	@Published public private(set) var isReconnectingInterface: Bool = false
	@Published public private(set) var networkActionMessage: String?
	@Published public private(set) var authSessionState: AuthSessionState

	public var preferredColorScheme: ColorScheme? {
		selectedAppearanceMode.preferredColorScheme
	}

	public var isAuthenticated: Bool {
		authSessionState.isAuthenticated
	}

	public var showsGuestSignInPrompt: Bool {
		!isAuthenticated
	}

	public var accountStatusSubtitle: String {
		resolvedAccountSubtitle(for: authSessionState)
	}

	public let userSettingsViewModel: UserSettingsViewModel
	public let permissionsViewModel: PermissionsViewModel
	public let localNetworkDiscoveryViewModel: LocalNetworkDiscoveryViewModel
	public let appearanceViewModel: AppearanceSettingsViewModel

	private let identityPort: any LocalIdentityPort
	private let authSessionProvider: any AuthSessionProviding
	private let interfaceStateSnapshot: NetworkInterfaceStateSnapshot
	private var cancellables: Set<AnyCancellable> = []
	private var identityObservationTask: Task<Void, Never>?

	public init(
		identityPort: any LocalIdentityPort,
		networkTransportPort: any NetworkTransportPort,
		peerDirectoryPort: any PeerDirectoryPort,
		accountStore: (any UserAccountStoring)? = nil,
		permissionInspector: (any PermissionStatusInspecting)? = nil,
		settingsOpener: (any SystemSettingsOpening)? = nil,
		appearanceStore: (any AppearancePreferencesStoring)? = nil,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		authService: (any AuthAuthenticating)? = nil,
		emailDomainValidator: any EmailDomainValidating = AllowAllEmailDomainValidator(),
		deviceSessionManager: (any AccountDeviceSessionManaging)? = nil,
		trustedContactsManager: (any TrustedContactsAccountManaging)? = nil,
		updateUserProfileUseCase: UpdateUserProfileUseCase? = nil,
		signOutUseCase: SignOutUseCase? = nil,
		deleteAccountUseCase: DeleteAccountUseCase? = nil
	) {
		let initialIdentity = identityPort.currentIdentity()
		let initialStatus = networkTransportPort.currentNetworkStatusDescription()
		let initialState = resolvedFallbackNetworkState(from: initialStatus)
		let stateSnapshot = NetworkInterfaceStateSnapshot(initialState: initialState)
		let resolvedOpener = settingsOpener ?? ApplicationSystemSettingsOpener()
		let resolvedInspector =
			permissionInspector
			?? SystemPermissionInspector(localNetworkStatusProvider: {
				stateSnapshot.read()
			})
		let resolvedAccountStore =
			accountStore
			?? LocalUserAccountStore(defaultUsernameProvider: {
				identityPort.currentIdentity().displayAlias
			})
		let resolvedAppearanceStore = appearanceStore ?? LocalAppearancePreferencesStore()
		let appearanceChild = AppearanceSettingsViewModel(preferencesStore: resolvedAppearanceStore)

		self.identityPort = identityPort
		self.authSessionProvider = authSessionProvider
		self.interfaceStateSnapshot = stateSnapshot
		self.authSessionState = authSessionProvider.currentSession()
		self.displayUsername = initialIdentity.displayAlias
		self.avatarEmoji = initialIdentity.avatarEmoji
		self.selectedAppearanceMode = appearanceChild.selectedMode
		self.deviceAlias = initialIdentity.displayAlias
		self.downloadDestinationPath = "Files / AirShip / Received"
		self.networkStatusDescription = initialStatus
		self.networkInterfaceState = initialState
		self.certificateFingerprint = initialIdentity.fingerprintHex
		self.userSettingsViewModel = UserSettingsViewModel(
			accountStore: resolvedAccountStore,
			identityPort: identityPort,
			peerDirectoryPort: peerDirectoryPort,
			authSessionProvider: authSessionProvider,
			authService: authService,
			emailDomainValidator: emailDomainValidator,
			deviceSessionManager: deviceSessionManager,
			trustedContactsManager: trustedContactsManager,
			updateUserProfileUseCase: updateUserProfileUseCase,
			signOutUseCase: signOutUseCase,
			deleteAccountUseCase: deleteAccountUseCase
		)
		self.permissionsViewModel = PermissionsViewModel(
			inspector: resolvedInspector,
			settingsOpener: resolvedOpener,
			downloadDestinationPath: "Files / AirShip / Received"
		)
		self.localNetworkDiscoveryViewModel = LocalNetworkDiscoveryViewModel(
			networkController: CoreBridgeNetworkAdapter(
				networkTransportPort: networkTransportPort,
				identityPort: identityPort
			),
			settingsOpener: resolvedOpener,
			deviceSessionManager: deviceSessionManager
		)
		self.appearanceViewModel = appearanceChild

		bindChildViewModels()
		startObservingIdentity()
	}

	deinit {
		identityObservationTask?.cancel()
	}

	public func loadUserProfile() async {
		await userSettingsViewModel.loadProfile()
	}

	public func startObservingAuthSession() async {
		for await session in authSessionProvider.observeSession() {
			await applyAuthSessionState(session)
		}
	}

	public func startObservingNetworkStatus() async {
		await localNetworkDiscoveryViewModel.startObservingNetworkStatus()
	}

	public func refreshNetworkStatus() {
		localNetworkDiscoveryViewModel.refreshNetworkStatus()
		syncMirroredNetworkSummary()
	}

	public func reconnectNetworkInterface() {
		Task {
			await performReconnectNetworkInterface()
		}
	}

	public func performReconnectNetworkInterface() async {
		guard !isReconnectingInterface else { return }
		isReconnectingInterface = true
		networkActionMessage = nil
		defer { isReconnectingInterface = false }

		await localNetworkDiscoveryViewModel.performReconnectNetworkInterface()
		syncMirroredNetworkSummary()
		networkActionMessage = localNetworkDiscoveryViewModel.networkActionMessage
	}

	public func resetCertificateIdentity() {
		Task {
			await performResetCertificateIdentity()
		}
	}

	public func performResetCertificateIdentity() async {
		await localNetworkDiscoveryViewModel.performResetCertificateIdentity()
		certificateFingerprint = localNetworkDiscoveryViewModel.certificateFingerprint
		deviceAlias = identityPort.currentIdentity().displayAlias
		statusBannerMessage = localNetworkDiscoveryViewModel.identityStatusMessage
	}

	public func saveAlias() {
		Task {
			await performSaveAlias()
		}
	}

	public func performSaveAlias() async {
		let trimmed = deviceAlias.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		do {
			try await identityPort.updateAlias(trimmed)
			deviceAlias = identityPort.currentIdentity().displayAlias
			displayUsername = deviceAlias
			statusBannerMessage = "Alias updated"
		} catch {
			statusBannerMessage = error.localizedDescription
		}
	}

	private func bindChildViewModels() {
		userSettingsViewModel.$profile
			.dropFirst()
			.sink { [weak self] updatedProfile in
				self?.applySyncedProfile(updatedProfile)
			}
			.store(in: &cancellables)

		appearanceViewModel.$selectedMode
			.dropFirst()
			.sink { [weak self] updatedMode in
				self?.selectedAppearanceMode = updatedMode
			}
			.store(in: &cancellables)

		localNetworkDiscoveryViewModel.$networkInterfaceState
			.dropFirst()
			.sink { [weak self] updatedState in
				self?.applyNetworkState(updatedState)
			}
			.store(in: &cancellables)
	}

	private func startObservingIdentity() {
		let stream = identityPort.identityStream
		identityObservationTask = Task { [weak self] in
			for await updatedIdentity in stream {
				guard !Task.isCancelled else { break }
				self?.applyLocalIdentity(updatedIdentity)
			}
		}
	}

	private func applyLocalIdentity(_ identity: LocalDeviceIdentity) {
		certificateFingerprint = identity.fingerprintHex
		deviceAlias = identity.displayAlias
	}

	private func applySyncedProfile(_ updatedProfile: UserAccountProfile) {
		displayUsername = updatedProfile.username
		avatarEmoji = updatedProfile.avatarEmoji
		deviceAlias = updatedProfile.username
	}

	private func syncMirroredNetworkSummary() {
		networkInterfaceState = localNetworkDiscoveryViewModel.networkInterfaceState
		networkStatusDescription = localNetworkDiscoveryViewModel.networkStatusDescription
		interfaceStateSnapshot.write(networkInterfaceState)
		permissionsViewModel.updateLocalNetworkState(networkInterfaceState)
	}

	private func applyAuthSessionState(_ session: AuthSessionState) async {
		let previousSession = authSessionState
		authSessionState = session
		if session != previousSession {
			await loadUserProfile()
		}
	}

	private func applyNetworkState(_ updatedState: NetworkInterfaceState) {
		networkInterfaceState = updatedState
		networkStatusDescription = updatedState.statusDescription
		interfaceStateSnapshot.write(updatedState)
		permissionsViewModel.updateLocalNetworkState(updatedState)
	}
}
