import Foundation

public typealias Peer = PeerBridgeModel

public protocol PeerDirectoryPort: Sendable {
	var peersStream: AsyncStream<[Peer]> { get }

	func listPeers() async throws -> [Peer]
	func listDiscoveredPeers() async throws -> [Peer]
	func addPeer(_ peer: Peer) async throws
	func removePeer(id: String) async throws -> Bool
	func setPeerTrust(id: String, isTrusted: Bool) async throws
	func revokeCloudTrustSession() async throws
}

extension PeerDirectoryPort {
	public func listDiscoveredPeers() async throws -> [Peer] {
		try await listPeers()
	}
}
