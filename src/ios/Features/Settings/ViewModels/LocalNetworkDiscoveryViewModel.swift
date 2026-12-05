import Combine
import Foundation

// -----------------------------------------------------------------------------
// 1. State Mapping Helper
// -----------------------------------------------------------------------------

private func resolvedFallbackInterfaceState(from statusDescription: String) -> NetworkInterfaceState {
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

// -----------------------------------------------------------------------------
// 2. LocalNetworkDiscoveryViewModel
// -----------------------------------------------------------------------------

@MainActor
public final class LocalNetworkDiscoveryViewModel: ObservableObject {
	@Published public private(set) var networkInterfaceState: NetworkInterfaceState
	@Published public private(set) var networkStatusDescription: String
	@Published public private(set) var certificateFingerprint: String
	@Published public private(set) var isReconnectingInterface: Bool = false
	@Published public private(set) var networkActionMessage: String?
	@Published public private(set) var identityStatusMessage: String?

	private let networkController: any NetworkDiscoveryControlling
	private let settingsOpener: any SystemSettingsOpening
	private let onNetworkStateChanged: @MainActor (NetworkInterfaceState) -> Void
	private let onIdentityReset: @MainActor () -> Void

	public init(
		networkController: any NetworkDiscoveryControlling,
		settingsOpener: any SystemSettingsOpening,
		onNetworkStateChanged: @escaping @MainActor (NetworkInterfaceState) -> Void = { _ in },
		onIdentityReset: @escaping @MainActor () -> Void = {}
	) {
		let initialDescription = networkController.currentNetworkStatusDescription()
		self.networkController = networkController
		self.settingsOpener = settingsOpener
		self.onNetworkStateChanged = onNetworkStateChanged
		self.onIdentityReset = onIdentityReset
		self.networkStatusDescription = initialDescription
		self.networkInterfaceState = resolvedFallbackInterfaceState(from: initialDescription)
		self.certificateFingerprint = networkController.currentCertificateFingerprint()
	}

	public func startObservingNetworkStatus() async {
		for await updatedState in networkController.observeNetworkStatus() {
			applyNetworkState(updatedState)
		}
	}

	public func refreshNetworkStatus() {
		let latestDescription = networkController.currentNetworkStatusDescription()
		networkStatusDescription = latestDescription
		if networkInterfaceState.statusDescription != latestDescription {
			networkInterfaceState = resolvedFallbackInterfaceState(from: latestDescription)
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
			try await networkController.restartNetworkInterface()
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
			try await networkController.resetLocalIdentity()
			refreshFingerprint()
			identityStatusMessage = "Identity regenerated"
			onIdentityReset()
		} catch {
			identityStatusMessage = error.localizedDescription
		}
	}

	public func openLocalNetworkSettings() {
		let didOpen = settingsOpener.openApplicationSettings()
		if didOpen {
			networkActionMessage = nil
		} else {
			networkActionMessage = "Unable to open system Settings."
		}
	}

	public func refreshFingerprint() {
		certificateFingerprint = networkController.currentCertificateFingerprint()
	}

	private func applyNetworkState(_ updatedState: NetworkInterfaceState) {
		networkInterfaceState = updatedState
		networkStatusDescription = updatedState.statusDescription
		onNetworkStateChanged(updatedState)
	}
}
