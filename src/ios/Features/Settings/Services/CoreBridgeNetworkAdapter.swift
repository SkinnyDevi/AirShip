import Foundation

// -----------------------------------------------------------------------------
// 1. CoreBridge Network Discovery Adapter
// -----------------------------------------------------------------------------

public final class CoreBridgeNetworkAdapter: NetworkDiscoveryControlling {
	private let coreBridge: any AirShipCoreBridgeProtocol

	public init(coreBridge: any AirShipCoreBridgeProtocol) {
		self.coreBridge = coreBridge
	}

	public func currentNetworkStatusDescription() -> String {
		coreBridge.getNetworkStatusDescription()
	}

	public func currentCertificateFingerprint() -> String {
		coreBridge.getLocalFingerprint()
	}

	public func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState> {
		coreBridge.observeNetworkStatus()
	}

	public func restartNetworkInterface() async throws {
		try await coreBridge.restartNetworkInterface()
	}

	public func resetLocalIdentity() async throws {
		try await coreBridge.resetLocalIdentity()
	}
}
