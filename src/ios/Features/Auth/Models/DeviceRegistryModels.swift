import Foundation

public struct RegisteredDeviceRecord: Identifiable, Equatable, Sendable {
	public var id: String { userNameId }
	public let userNameId: String
	public let deviceName: String
	public let displayAlias: String
	public let avatarEmoji: String
	public let fingerprintHex: String
	public let publicKeyBase64: String
	public let platform: String
	public let ownerUid: String

	public init(
		userNameId: String,
		deviceName: String,
		displayAlias: String,
		avatarEmoji: String = TransferProtocolConstants.defaultAvatarEmoji,
		fingerprintHex: String,
		publicKeyBase64: String,
		platform: String = "ios",
		ownerUid: String
	) {
		self.userNameId = userNameId
		self.deviceName = resolvedPeerDeviceName(deviceName)
		self.displayAlias = displayAlias
		self.avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji)
		self.fingerprintHex = fingerprintHex
		self.publicKeyBase64 = publicKeyBase64
		self.platform = platform
		self.ownerUid = ownerUid
	}
}

public struct PeerDirectoryEntry: Identifiable, Equatable, Sendable {
	public var id: String { userNameId }
	public let ownerUid: String
	public let userNameId: String
	public let displayAlias: String
	public let deviceName: String
	public let avatarEmoji: String
	public let fingerprintHex: String

	public init(
		ownerUid: String,
		userNameId: String,
		displayAlias: String,
		deviceName: String = "",
		avatarEmoji: String = TransferProtocolConstants.defaultAvatarEmoji,
		fingerprintHex: String
	) {
		self.ownerUid = ownerUid
		self.userNameId = userNameId
		self.displayAlias = displayAlias
		self.deviceName = resolvedPeerDeviceName(deviceName)
		self.avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji)
		self.fingerprintHex = fingerprintHex
	}
}

public enum DeviceRegistryError: Error, LocalizedError, Equatable, Sendable {
	case authenticationRequired
	case syncFailed(String)
	case lookupFailed(String)
	case deletionFailed(String)

	public var errorDescription: String? {
		switch self {
		case .authenticationRequired:
			return AirShipLocalization.string("Sign in to sync your devices.")
		case .syncFailed(let reason):
			return AirShipLocalization.string("Unable to sync device registration: \(reason)")
		case .lookupFailed(let reason):
			return AirShipLocalization.string("Unable to look up peer directory: \(reason)")
		case .deletionFailed(let reason):
			return AirShipLocalization.string("Unable to remove registered device: \(reason)")
		}
	}
}
