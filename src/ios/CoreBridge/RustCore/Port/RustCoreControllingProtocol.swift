import AirShipDomain
import Foundation

public protocol RustCoreControlling: Sendable {
	func getLocalIdentity() throws -> LocalDeviceIdentity
	func updateLocalAlias(_ updatedAlias: String) throws -> LocalDeviceIdentity
	func updateLocalAvatarEmoji(_ updatedEmoji: String) throws -> LocalDeviceIdentity
	func updateLocalDeviceName(_ updatedDeviceName: String) throws -> LocalDeviceIdentity
	func resetLocalIdentity(defaultAlias: String) throws -> LocalDeviceIdentity
	func startListening(
		bindHost: String,
		port: UInt16,
		onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void
	) throws -> UInt16
	func stopListening() throws
	func listAllPeers() throws -> [PeerBridgeModel]
	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws
	func setPeerTrustStatus(peerIdentifier: String, isTrusted: Bool) throws
	func removePeer(identifier: String) throws -> Bool
	func sendPackage(
		host: String,
		port: UInt16,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws
	func cancelOutgoingTransfer()
	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws -> [DownloadedItemResult]
	func finishIncomingPackage(packageId: String) throws
	func rejectIncomingPackage(packageId: String, reason: String) throws
}
