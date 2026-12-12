import AirShipDomain
import Foundation

internal final class FallbackUnavailableRustCore: RustCoreControlling, @unchecked Sendable {
	private let initializationError: CoreBridgeError
	private let fallbackIdentity = LocalDeviceIdentity(
		userNameId: "USER_UNAVAILABLE",
		displayAlias: "AirShip",
		fingerprintHex: String(repeating: "0", count: 64),
		publicKeyBytes: Data()
	)

	init(error: Error) {
		self.initializationError = mapFfiError(error)
	}

	func getLocalIdentity() throws -> LocalDeviceIdentity { fallbackIdentity }
	func updateLocalAlias(_ updatedAlias: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func updateLocalAvatarEmoji(_ updatedEmoji: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func updateLocalDeviceName(_ updatedDeviceName: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func resetLocalIdentity(defaultAlias: String) throws -> LocalDeviceIdentity {
		throw initializationError
	}
	func startListening(
		bindHost: String,
		port: UInt16,
		onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void
	) throws -> UInt16 {
		throw initializationError
	}
	func stopListening() throws {}
	func listAllPeers() throws -> [PeerBridgeModel] { [] }
	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws {
		throw initializationError
	}
	func setPeerTrustStatus(peerIdentifier: String, isTrusted: Bool) throws {
		throw initializationError
	}
	func removePeer(identifier: String) throws -> Bool { throw initializationError }
	func sendPackage(
		host: String,
		port: UInt16,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws {
		throw initializationError
	}
	func cancelOutgoingTransfer() {}
	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws -> [DownloadedItemResult] {
		throw initializationError
	}
	func finishIncomingPackage(packageId: String) throws {}
	func rejectIncomingPackage(packageId: String, reason: String) throws {}
}
