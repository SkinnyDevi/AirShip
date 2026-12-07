import Foundation

public struct LocalDeviceIdentity: Equatable, Sendable {
	public let userNameId: String
	public let displayAlias: String
	public let fingerprintHex: String
	public let publicKeyBytes: Data
	public let avatarEmoji: String

	public init(
		userNameId: String,
		displayAlias: String,
		fingerprintHex: String,
		publicKeyBytes: Data,
		avatarEmoji: String = TransferProtocolConstants.defaultAvatarEmoji
	) {
		self.userNameId = userNameId
		self.displayAlias = displayAlias
		self.fingerprintHex = fingerprintHex
		self.publicKeyBytes = publicKeyBytes
		self.avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji)
	}
}
