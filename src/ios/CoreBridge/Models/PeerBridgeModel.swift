import Combine
import Foundation

public func resolvedPeerAvatarEmoji(_ rawEmoji: String?) -> String {
	let trimmed = (rawEmoji ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmed.isEmpty ? TransferProtocolConstants.defaultAvatarEmoji : trimmed
}

public struct PeerBridgeModel: Identifiable, Equatable, Sendable {
	public let id: String
	public let displayAlias: String
	public let fingerprintHex: String
	public let isTrusted: Bool
	public let avatarEmoji: String
	public let deviceName: String
	public let isOwnAccountDevice: Bool

	public init(
		id: String,
		displayAlias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String = TransferProtocolConstants.defaultAvatarEmoji,
		deviceName: String = "",
		isOwnAccountDevice: Bool = false
	) {
		self.id = id
		self.displayAlias = displayAlias
		self.fingerprintHex = fingerprintHex
		self.isTrusted = isTrusted
		self.avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji)
		self.deviceName = resolvedPeerDeviceName(deviceName)
		self.isOwnAccountDevice = isOwnAccountDevice
	}
}
