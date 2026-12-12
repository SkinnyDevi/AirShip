import AirShipDomain
import Combine
import Foundation

public protocol AirShipCoreBridgeProtocol:
	LocalIdentityPort,
	NetworkTransportPort,
	PeerDirectoryPort,
	PackageSenderPort,
	PackageReceiverPort
{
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

	// MARK: - LocalIdentityPort

	public var identityStream: AsyncStream<LocalDeviceIdentity> {
		let snapshot = currentIdentity()
		return AsyncStream { continuation in
			continuation.yield(snapshot)
			continuation.finish()
		}
	}

	public func currentIdentity() -> LocalDeviceIdentity {
		LocalDeviceIdentity(
			userNameId: getLocalUserNameId(),
			displayAlias: getLocalDisplayAlias(),
			fingerprintHex: getLocalFingerprint(),
			publicKeyBytes: Data(base64Encoded: getLocalPublicKeyBase64()) ?? Data(),
			avatarEmoji: getLocalAvatarEmoji(),
			deviceName: getLocalDeviceName()
		)
	}

	public func updateAlias(_ updatedAlias: String) async throws {
		try await updateLocalAlias(updatedAlias)
	}

	public func updateAvatarEmoji(_ updatedEmoji: String) async throws {
		try await updateLocalAvatarEmoji(updatedEmoji)
	}

	public func updateDeviceName(_ updatedDeviceName: String) async throws {
		try await updateLocalDeviceName(updatedDeviceName)
	}

	public func resetIdentity() async throws {
		try await resetLocalIdentity()
	}

	// MARK: - NetworkTransportPort

	public var networkStateStream: AsyncStream<NetworkInterfaceState> {
		observeNetworkStatus()
	}

	public func currentNetworkStatusDescription() -> String {
		getNetworkStatusDescription()
	}

	public func start() async throws {
		try await startBroadcasting()
	}

	public func stop() async throws {
		try await stopBroadcasting()
	}

	public func restart() async throws {
		try await restartNetworkInterface()
	}

	public func handleAppForegrounded() async throws {
		try await startBroadcasting()
	}

	// MARK: - PeerDirectoryPort

	public var peersStream: AsyncStream<[Peer]> {
		observeDiscoveredPeers()
	}

	public func addPeer(_ peer: Peer) async throws {
		try await addPeer(
			identifier: peer.id,
			alias: peer.displayAlias,
			fingerprintHex: peer.fingerprintHex,
			isTrusted: peer.isTrusted,
			avatarEmoji: peer.avatarEmoji,
			deviceName: peer.deviceName
		)
	}

	public func removePeer(id: String) async throws -> Bool {
		try await removePeer(identifier: id)
	}

	public func setPeerTrust(id: String, isTrusted: Bool) async throws {
		try await setPeerTrust(peerIdentifier: id, isTrusted: isTrusted)
	}

	// MARK: - PackageReceiverPort

	public var incomingPackageEvents: AsyncStream<IncomingPackageEvent> {
		observeIncomingPackageEvents()
	}

	public func downloadItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult] {
		try await downloadIncomingItems(
			packageId: packageId,
			itemIds: itemIds,
			onProgress: onProgress
		)
	}

	public func finishPackage(packageId: String) async {
		await finishIncomingPackage(packageId: packageId)
	}

	public func rejectPackage(packageId: String, reason: String) async {
		await rejectIncomingPackage(packageId: packageId, reason: reason)
	}
}
