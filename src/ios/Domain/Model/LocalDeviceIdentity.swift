import Foundation

public func resolvedPeerDeviceName(_ rawDeviceName: String?) -> String {
	return (rawDeviceName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}

public struct LocalDeviceIdentity: Equatable, Sendable {
	public let userNameId: String
	public let displayAlias: String
	public let fingerprintHex: String
	public let publicKeyBytes: Data
	public let avatarEmoji: String
	public let deviceName: String

	public init(
		userNameId: String,
		displayAlias: String,
		fingerprintHex: String,
		publicKeyBytes: Data,
		avatarEmoji: String = TransferProtocolConstants.defaultAvatarEmoji,
		deviceName: String = ""
	) {
		self.userNameId = userNameId
		self.displayAlias = displayAlias
		self.fingerprintHex = fingerprintHex
		self.publicKeyBytes = publicKeyBytes
		self.avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji)
		self.deviceName = resolvedPeerDeviceName(deviceName)
	}
}
