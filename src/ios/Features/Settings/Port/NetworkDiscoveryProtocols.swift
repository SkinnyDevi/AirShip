import AirShipDomain
import Foundation

public protocol NetworkDiscoveryControlling: Sendable {
	func currentNetworkStatusDescription() -> String
	func currentCertificateFingerprint() -> String
	func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState>
	func observeIdentity() -> AsyncStream<LocalDeviceIdentity>
	func restartNetworkInterface() async throws
	func resetLocalIdentity() async throws
}

extension NetworkDiscoveryControlling {
	public func observeIdentity() -> AsyncStream<LocalDeviceIdentity> {
		AsyncStream { $0.finish() }
	}
}
