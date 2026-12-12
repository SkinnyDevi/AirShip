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
private final class SettingsCoordinatorRelay {
	var onProfileChanged: @MainActor (UserAccountProfile) -> Void = { _ in }
	var onUserIdentityChanged: @MainActor () -> Void = {}
	var onNetworkStateChanged: @MainActor (NetworkInterfaceState) -> Void = { _ in }
	var onNetworkIdentityReset: @MainActor () -> Void = {}
	var onAppearanceModeChanged: @MainActor (AppearanceMode) -> Void = { _ in }
	var onDeviceRegistrationChanged: @MainActor () -> Void = {}
	var onBeforeSignOut: @MainActor () async -> Void = {}
	var onBeforeAccountDeletion: @MainActor () async throws -> Void = {}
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
	private let onIdentityChanged: @MainActor () -> Void
	private let onDeviceSyncNeeded: @MainActor () -> Void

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
		onBeforeSignOut: @escaping @MainActor () async -> Void = {},
		onBeforeAccountDeletion: @escaping @MainActor () async throws -> Void = {},
		onDeviceSyncNeeded: @escaping @MainActor () -> Void = {},
		onIdentityChanged: @escaping @MainActor () -> Void = {}
	) {
		let initialIdentity = identityPort.currentIdentity()
		let initialAlias = initialIdentity.displayAlias
		let initialStatus = networkTransportPort.currentNetworkStatusDescription()
		let initialState = resolvedFallbackNetworkState(from: initialStatus)
		let stateSnapshot = NetworkInterfaceStateSnapshot(initialState: initialState)
		let relay = SettingsCoordinatorRelay()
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
		let appearanceChild = Self.buildAppearanceViewModel(
			store: resolvedAppearanceStore, relay: relay)

		self.identityPort = identityPort
		self.authSessionProvider = authSessionProvider
		self.interfaceStateSnapshot = stateSnapshot
		self.onIdentityChanged = onIdentityChanged
		self.onDeviceSyncNeeded = onDeviceSyncNeeded
		relay.onBeforeSignOut = onBeforeSignOut
		relay.onBeforeAccountDeletion = onBeforeAccountDeletion
		self.authSessionState = authSessionProvider.currentSession()
		self.displayUsername = initialAlias
		self.avatarEmoji = initialIdentity.avatarEmoji
		self.selectedAppearanceMode = appearanceChild.selectedMode
		self.deviceAlias = initialAlias
		self.downloadDestinationPath = "Files / AirShip / Received"
		self.networkStatusDescription = initialStatus
		self.networkInterfaceState = initialState
		self.certificateFingerprint = initialIdentity.fingerprintHex
		self.userSettingsViewModel = Self.buildUserSettingsViewModel(
			store: resolvedAccountStore,
			identityPort: identityPort,
			peerDirectoryPort: peerDirectoryPort,
			authSessionProvider: authSessionProvider,
			authService: authService,
			emailDomainValidator: emailDomainValidator,
			relay: relay
		)
		self.permissionsViewModel = PermissionsViewModel(
			inspector: resolvedInspector,
			settingsOpener: resolvedOpener,
			downloadDestinationPath: "Files / AirShip / Received"
		)
		self.localNetworkDiscoveryViewModel = Self.buildNetworkDiscoveryViewModel(
			networkTransportPort: networkTransportPort,
			identityPort: identityPort,
			settingsOpener: resolvedOpener,
			relay: relay
		)
		self.appearanceViewModel = appearanceChild

		bindRelay(relay)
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
			onIdentityChanged()
		} catch {
			statusBannerMessage = error.localizedDescription
		}
	}

	private static func buildUserSettingsViewModel(
		store: any UserAccountStoring,
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: any PeerDirectoryPort,
		authSessionProvider: any AuthSessionProviding,
		authService: (any AuthAuthenticating)?,
		emailDomainValidator: any EmailDomainValidating,
		relay: SettingsCoordinatorRelay
	) -> UserSettingsViewModel {
		UserSettingsViewModel(
			accountStore: store,
			identitySynchronizer: CoreBridgeIdentitySynchronizer(identityPort: identityPort),
			authSessionProvider: authSessionProvider,
			authService: authService,
			emailDomainValidator: emailDomainValidator,
			trustRevoker: CoreBridgeTrustRevoker(peerDirectoryPort: peerDirectoryPort),
			onProfileChanged: { updatedProfile in relay.onProfileChanged(updatedProfile) },
			onIdentityChanged: { relay.onUserIdentityChanged() },
			onBeforeSignOut: { await relay.onBeforeSignOut() },
			onBeforeAccountDeletion: { try await relay.onBeforeAccountDeletion() }
		)
	}

	private static func buildNetworkDiscoveryViewModel(
		networkTransportPort: any NetworkTransportPort,
		identityPort: any LocalIdentityPort,
		settingsOpener: any SystemSettingsOpening,
		relay: SettingsCoordinatorRelay
	) -> LocalNetworkDiscoveryViewModel {
		LocalNetworkDiscoveryViewModel(
			networkController: CoreBridgeNetworkAdapter(
				networkTransportPort: networkTransportPort,
				identityPort: identityPort
			),
			settingsOpener: settingsOpener,
			onNetworkStateChanged: { state in relay.onNetworkStateChanged(state) },
			onIdentityReset: { relay.onNetworkIdentityReset() }
		)
	}

	private static func buildAppearanceViewModel(
		store: any AppearancePreferencesStoring,
		relay: SettingsCoordinatorRelay
	) -> AppearanceSettingsViewModel {
		AppearanceSettingsViewModel(
			preferencesStore: store,
			onModeChanged: { updatedMode in relay.onAppearanceModeChanged(updatedMode) }
		)
	}

	private func bindRelay(_ relay: SettingsCoordinatorRelay) {
		relay.onProfileChanged = { [weak self] updatedProfile in
			self?.applySyncedProfile(updatedProfile)
		}
		relay.onUserIdentityChanged = { [weak self] in
			self?.handleChildIdentityChanged()
		}
		relay.onNetworkStateChanged = { [weak self] updatedState in
			self?.applyNetworkState(updatedState)
		}
		relay.onNetworkIdentityReset = { [weak self] in
			self?.handleNetworkIdentityReset()
		}
		relay.onAppearanceModeChanged = { [weak self] updatedMode in
			self?.selectedAppearanceMode = updatedMode
		}
	}

	private func applySyncedProfile(_ updatedProfile: UserAccountProfile) {
		displayUsername = updatedProfile.username
		avatarEmoji = updatedProfile.avatarEmoji
		deviceAlias = updatedProfile.username
		onDeviceSyncNeeded()
	}

	private func handleChildIdentityChanged() {
		localNetworkDiscoveryViewModel.refreshFingerprint()
		refreshIdentitySummary()
		onDeviceSyncNeeded()
		onIdentityChanged()
	}

	private func handleNetworkIdentityReset() {
		refreshIdentitySummary()
		onDeviceSyncNeeded()
		onIdentityChanged()
	}

	private func refreshIdentitySummary() {
		let identity = identityPort.currentIdentity()
		certificateFingerprint = identity.fingerprintHex
		deviceAlias = identity.displayAlias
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
