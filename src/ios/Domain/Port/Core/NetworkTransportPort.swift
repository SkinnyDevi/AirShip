import Foundation

public protocol NetworkTransportPort: Sendable {
	var networkStateStream: AsyncStream<NetworkInterfaceState> { get }

	func currentNetworkStatusDescription() -> String
	func start() async throws
	func stop() async throws
	func restart() async throws
	func refreshDiscovery() async throws
	func handleAppForegrounded() async throws
}

extension NetworkTransportPort {
	public func currentNetworkStatusDescription() -> String {
		NetworkInterfaceState.starting.statusDescription
	}

	public func handleAppForegrounded() async throws {
		try await start()
	}
}
