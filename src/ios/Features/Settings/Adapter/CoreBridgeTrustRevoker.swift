import AirShipDomain
import Foundation

public final class CoreBridgeTrustRevoker: CloudTrustRevoking, Sendable {
	private let peerDirectoryPort: any PeerDirectoryPort

	public init(peerDirectoryPort: any PeerDirectoryPort) {
		self.peerDirectoryPort = peerDirectoryPort
	}

	public func revokeCloudTrustSession() async throws {
		try await peerDirectoryPort.revokeCloudTrustSession()
	}
}
