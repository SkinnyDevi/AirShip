import AirShipDomain
import Combine
import Foundation

/// Protocol defining the interface for a Bonjour peer advertiser, which is responsible for
/// advertising the local device identity over Bonjour and handling incoming connections.
public protocol PeerAdvertiserProtocol: Sendable {
	/// Starts advertising the local device identity over Bonjour, and listens for incoming connections.
	/// The provided callbacks are invoked on the main actor.
	func startAdvertising(
		identity: LocalDeviceIdentity,
		onIncomingChannel: @escaping @Sendable (any FramedByteChannel) -> Void,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws
	func stopAdvertising() async
	func currentListeningPort() async -> UInt16?
}
