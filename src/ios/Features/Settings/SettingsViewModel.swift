import Combine
import Foundation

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
public final class SettingsViewModel: ObservableObject {
	@Published public var deviceAlias: String
	@Published public var downloadDestinationPath: String
	@Published public private(set) var networkInterfaceState: NetworkInterfaceState
	@Published public private(set) var networkStatusDescription: String
	@Published public private(set) var certificateFingerprint: String
	@Published public private(set) var statusBannerMessage: String?
	@Published public private(set) var isReconnectingInterface: Bool = false
	@Published public private(set) var networkActionMessage: String?

	private let coreBridge: AirShipCoreBridgeProtocol
	private let onIdentityChanged: @MainActor () -> Void

	public init(
		coreBridge: AirShipCoreBridgeProtocol,
		onIdentityChanged: @escaping @MainActor () -> Void = {}
	) {
		let initialStatus = coreBridge.getNetworkStatusDescription()
		self.coreBridge = coreBridge
		self.onIdentityChanged = onIdentityChanged
		self.deviceAlias = coreBridge.getLocalDisplayAlias()
		self.downloadDestinationPath = "Files / AirShip / Received"
		self.networkStatusDescription = initialStatus
		self.networkInterfaceState = resolvedFallbackNetworkState(from: initialStatus)
		self.certificateFingerprint = coreBridge.getLocalFingerprint()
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

	private func applyNetworkState(_ updatedState: NetworkInterfaceState) {
		networkInterfaceState = updatedState
		networkStatusDescription = updatedState.statusDescription
	}

	public func resetCertificateIdentity() {
		Task {
			await performResetCertificateIdentity()
		}
	}

	public func performResetCertificateIdentity() async {
		do {
			try await coreBridge.resetLocalIdentity()
			certificateFingerprint = coreBridge.getLocalFingerprint()
			deviceAlias = coreBridge.getLocalDisplayAlias()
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
			statusBannerMessage = "Alias updated"
			onIdentityChanged()
		} catch {
			statusBannerMessage = error.localizedDescription
		}
	}
}
