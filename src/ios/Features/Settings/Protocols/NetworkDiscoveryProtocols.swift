import Foundation

// -----------------------------------------------------------------------------
// 1. Narrow Network Discovery Control Protocol (ISP)
// -----------------------------------------------------------------------------

public protocol NetworkDiscoveryControlling: Sendable {
	func currentNetworkStatusDescription() -> String
	func currentCertificateFingerprint() -> String
	func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState>
	func restartNetworkInterface() async throws
	func resetLocalIdentity() async throws
}
