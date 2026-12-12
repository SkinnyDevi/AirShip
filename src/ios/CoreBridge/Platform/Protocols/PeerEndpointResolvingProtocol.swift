import AirShipDomain
import Foundation
import Network
import dnssd

public protocol PeerEndpointResolving: Sendable {
	func resolve(endpoint: NWEndpoint) async throws -> ResolvedPeerEndpoint
}
