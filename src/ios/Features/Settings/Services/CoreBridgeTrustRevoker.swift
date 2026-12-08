import Foundation

public final class CoreBridgeTrustRevoker: CloudTrustRevoking, Sendable {
	private let coreBridge: any AirShipCoreBridgeProtocol

	public init(coreBridge: any AirShipCoreBridgeProtocol) {
		self.coreBridge = coreBridge
	}

	public func revokeCloudTrustSession() async throws {
		try await coreBridge.revokeCloudTrustSession()
	}
}
