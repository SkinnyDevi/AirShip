import AirShipDomain
import Foundation

public protocol BonjourPortAdvertising: Sendable {
	func startAdvertising(
		identity: LocalDeviceIdentity,
		port: UInt16,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws
	func stopAdvertising() async
	func currentAdvertisedPort() async -> UInt16?
}
