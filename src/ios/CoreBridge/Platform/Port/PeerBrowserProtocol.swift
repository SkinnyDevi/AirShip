import AirShipDomain
import Foundation
import Network

public protocol PeerBrowserProtocol: Sendable {
	func startBrowsing(
		localUserNameId: String,
		onPeersChanged: @escaping @Sendable ([DiscoveredPeerRecord]) -> Void,
		onFailure: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async
	func stopBrowsing() async
	func currentDiscoveredPeers() async -> [DiscoveredPeerRecord]
	func endpoint(forPeerId peerId: String) async -> NWEndpoint?
}
