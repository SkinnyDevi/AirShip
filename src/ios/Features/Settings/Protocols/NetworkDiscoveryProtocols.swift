import Foundation

public protocol NetworkDiscoveryControlling: Sendable {
	func currentNetworkStatusDescription() -> String
	func currentCertificateFingerprint() -> String
	func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState>
	func restartNetworkInterface() async throws
	func resetLocalIdentity() async throws
}
