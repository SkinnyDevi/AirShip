import Combine
import Foundation

public protocol AirShipCoreBridgeProtocol: Sendable {
	func getLocalUserNameId() -> String
	func getLocalDisplayAlias() -> String
	func getLocalAvatarEmoji() -> String
	func getLocalDeviceName() -> String
	func getLocalFingerprint() -> String
	func getLocalPublicKeyBase64() -> String
	func getNetworkStatusDescription() -> String
	func updateLocalAlias(_ updatedAlias: String) async throws
	func updateLocalAvatarEmoji(_ updatedEmoji: String) async throws
	func updateLocalDeviceName(_ updatedDeviceName: String) async throws
	func resetLocalIdentity() async throws
	func startBroadcasting() async throws
	func stopBroadcasting() async throws
	func restartNetworkInterface() async throws
	func refreshDiscovery() async throws
	func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState>
	func listPeers() async throws -> [PeerBridgeModel]
	func listDiscoveredPeers() async throws -> [PeerBridgeModel]
	func observeDiscoveredPeers() -> AsyncStream<[PeerBridgeModel]>
	func setPeerTrust(peerIdentifier: String, isTrusted: Bool) async throws
	func revokeCloudTrustSession() async throws
	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) async throws
	func removePeer(identifier: String) async throws -> Bool
	func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws
	func cancelOutgoingTransfer() async
	func observeIncomingPackageEvents() -> AsyncStream<IncomingPackageEvent>
	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult]
	func finishIncomingPackage(packageId: String) async
	func rejectIncomingPackage(packageId: String, reason: String) async
}

extension AirShipCoreBridgeProtocol {
	public func getLocalPublicKeyBase64() -> String {
		return ""
	}

	public func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool
	) async throws {
		try await addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: TransferProtocolConstants.defaultAvatarEmoji,
			deviceName: ""
		)
	}

	public func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String
	) async throws {
		try await addPeer(
			identifier: identifier,
			alias: alias,
			fingerprintHex: fingerprintHex,
			isTrusted: isTrusted,
			avatarEmoji: avatarEmoji,
			deviceName: ""
		)
	}
}
