import Combine
import Foundation

// -----------------------------------------------------------------------------
// 1. State Mapping & Callback Relay
// -----------------------------------------------------------------------------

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

@MainActor
private final class SettingsProfileCallbackRelay {
	var onProfileChanged: @MainActor (UserAccountProfile) -> Void = { _ in }
	var onIdentityChanged: @MainActor () -> Void = {}
}

// -----------------------------------------------------------------------------
// 2. Root Settings Coordinator ViewModel
// -----------------------------------------------------------------------------

@MainActor
public final class SettingsViewModel: ObservableObject {
	@Published public private(set) var displayUsername: String
	@Published public private(set) var avatarEmoji: String
	@Published public var deviceAlias: String
	@Published public var downloadDestinationPath: String
	@Published public private(set) var networkInterfaceState: NetworkInterfaceState
	@Published public private(set) var networkStatusDescription: String
	@Published public private(set) var certificateFingerprint: String
	@Published public private(set) var statusBannerMessage: String?
	@Published public private(set) var isReconnectingInterface: Bool = false
	@Published public private(set) var networkActionMessage: String?

	public let userSettingsViewModel: UserSettingsViewModel

	private let coreBridge: AirShipCoreBridgeProtocol
	private let onIdentityChanged: @MainActor () -> Void

	public init(
		coreBridge: AirShipCoreBridgeProtocol,
		accountStore: (any UserAccountStoring)? = nil,
		onIdentityChanged: @escaping @MainActor () -> Void = {}
	) {
		let initialAlias = coreBridge.getLocalDisplayAlias()
		let initialStatus = coreBridge.getNetworkStatusDescription()
		let relay = SettingsProfileCallbackRelay()
		let resolvedStore = accountStore
			?? LocalUserAccountStore(defaultUsernameProvider: { coreBridge.getLocalDisplayAlias() })

		self.coreBridge = coreBridge
		self.onIdentityChanged = onIdentityChanged
		self.displayUsername = initialAlias
		self.avatarEmoji = UserAccountDefaults.defaultAvatarEmoji
		self.deviceAlias = initialAlias
		self.downloadDestinationPath = "Files / AirShip / Received"
		self.networkStatusDescription = initialStatus
		self.networkInterfaceState = resolvedFallbackNetworkState(from: initialStatus)
		self.certificateFingerprint = coreBridge.getLocalFingerprint()
		self.userSettingsViewModel = UserSettingsViewModel(
			accountStore: resolvedStore,
			identitySynchronizer: CoreBridgeIdentitySynchronizer(coreBridge: coreBridge),
			onProfileChanged: { updatedProfile in
				relay.onProfileChanged(updatedProfile)
			},
			onIdentityChanged: {
				relay.onIdentityChanged()
			}
		)

		bindRelay(relay)
	}

	public func loadUserProfile() async {
		await userSettingsViewModel.loadProfile()
	}

	public func startObservingNetworkStatus() async {
		for await updatedState in coreBridge.observeNetworkStatus() {
			applyNetworkState(updatedState)
		}
	}

	public func refreshNetworkStatus() {
		let latestDescription = coreBridge.getNetworkStatusDescription()
		networkStatusDescription = latestDescription
		if networkInterfaceState.statusDescription != latestDescription {
			networkInterfaceState = resolvedFallbackNetworkState(from: latestDescription)
		}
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

		do {
			try await coreBridge.restartNetworkInterface()
			refreshNetworkStatus()
			networkActionMessage = "Network interface restarted"
		} catch {
			networkActionMessage = error.localizedDescription
		}
	}

	public func resetCertificateIdentity() {
		Task {
			await performResetCertificateIdentity()
		}
	}

	public func performResetCertificateIdentity() async {
		do {
			try await coreBridge.resetLocalIdentity()
			refreshIdentitySummary()
			statusBannerMessage = "Identity regenerated"
			onIdentityChanged()
		} catch {
			statusBannerMessage = error.localizedDescription
		}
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
			try await coreBridge.updateLocalAlias(trimmed)
			deviceAlias = coreBridge.getLocalDisplayAlias()
			displayUsername = deviceAlias
			statusBannerMessage = "Alias updated"
			onIdentityChanged()
		} catch {
			statusBannerMessage = error.localizedDescription
		}
	}

	private func bindRelay(_ relay: SettingsProfileCallbackRelay) {
		relay.onProfileChanged = { [weak self] updatedProfile in
			self?.applySyncedProfile(updatedProfile)
		}
		relay.onIdentityChanged = { [weak self] in
			self?.handleChildIdentityChanged()
		}
	}

	private func applySyncedProfile(_ updatedProfile: UserAccountProfile) {
		displayUsername = updatedProfile.username
		avatarEmoji = updatedProfile.avatarEmoji
		deviceAlias = updatedProfile.username
	}

	private func handleChildIdentityChanged() {
		refreshIdentitySummary()
		onIdentityChanged()
	}

	private func refreshIdentitySummary() {
		certificateFingerprint = coreBridge.getLocalFingerprint()
		deviceAlias = coreBridge.getLocalDisplayAlias()
	}

	private func applyNetworkState(_ updatedState: NetworkInterfaceState) {
		networkInterfaceState = updatedState
		networkStatusDescription = updatedState.statusDescription
	}
}
