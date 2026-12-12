import AirShipDomain
import Foundation

public final class CoreBridgeNetworkAdapter: NetworkDiscoveryControlling {
	private let networkTransportPort: any NetworkTransportPort
	private let identityPort: any LocalIdentityPort

	public init(
		networkTransportPort: any NetworkTransportPort,
		identityPort: any LocalIdentityPort
	) {
		self.networkTransportPort = networkTransportPort
		self.identityPort = identityPort
	}

	public func currentNetworkStatusDescription() -> String {
		networkTransportPort.currentNetworkStatusDescription()
	}

	public func currentCertificateFingerprint() -> String {
		identityPort.currentIdentity().fingerprintHex
	}

	public func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState> {
		networkTransportPort.networkStateStream
	}

	public func observeIdentity() -> AsyncStream<LocalDeviceIdentity> {
		identityPort.identityStream
	}

	public func restartNetworkInterface() async throws {
		try await networkTransportPort.restart()
	}

	public func resetLocalIdentity() async throws {
		try await identityPort.resetIdentity()
	}
}
