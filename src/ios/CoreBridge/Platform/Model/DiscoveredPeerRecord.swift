import AirShipDomain
import Foundation
import Network

public struct DiscoveredPeerRecord: Equatable, Sendable {
	public let peerModel: PeerBridgeModel
	public let endpoint: NWEndpoint
	public let prefersWifiInterface: Bool

	public init(
		peerModel: PeerBridgeModel,
		endpoint: NWEndpoint,
		prefersWifiInterface: Bool = false
	) {
		self.peerModel = peerModel
		self.endpoint = endpoint
		self.prefersWifiInterface = prefersWifiInterface
	}
}
