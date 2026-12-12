import Foundation

private func trimmedNonEmpty(_ rawValue: String?) -> String? {
	guard let rawValue else { return nil }
	let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmed.isEmpty ? nil : trimmed
}

public struct TrustedContactRecord: Identifiable, Equatable, Sendable {
	public var id: String { peerIdentifier }
	public let peerIdentifier: String
	public let displayAlias: String
	public let deviceName: String
	public let avatarEmoji: String
	public let fingerprintHex: String
	public let isTrusted: Bool
	public let linkedUid: String?

	public init(
		peerIdentifier: String,
		displayAlias: String,
		deviceName: String = "",
		avatarEmoji: String = TransferProtocolConstants.defaultAvatarEmoji,
		fingerprintHex: String,
		isTrusted: Bool = true,
		linkedUid: String? = nil
	) {
		self.peerIdentifier = peerIdentifier
		self.displayAlias = displayAlias
		self.deviceName = deviceName
		self.avatarEmoji = avatarEmoji
		self.fingerprintHex = fingerprintHex
		self.isTrusted = isTrusted
		self.linkedUid = linkedUid
	}

	public func normalized() -> TrustedContactRecord {
		let trimmedPeerId = peerIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
		let trimmedAlias = displayAlias.trimmingCharacters(in: .whitespacesAndNewlines)
		return TrustedContactRecord(
			peerIdentifier: trimmedPeerId,
			displayAlias: trimmedAlias.isEmpty ? trimmedPeerId : trimmedAlias,
			deviceName: resolvedPeerDeviceName(deviceName),
			avatarEmoji: resolvedPeerAvatarEmoji(avatarEmoji),
			fingerprintHex: fingerprintHex.trimmingCharacters(in: .whitespacesAndNewlines),
			isTrusted: isTrusted,
			linkedUid: trimmedNonEmpty(linkedUid)
		)
	}
}

public enum TrustedContactsError: Error, LocalizedError, Equatable, Sendable {
	case authenticationRequired
	case invalidPeerIdentifier
	case syncFailed(String)
	case deletionFailed(String)

	public var errorDescription: String? {
		switch self {
		case .authenticationRequired:
			return AirShipLocalization.string(
				"Sign in with an AirShip account to sync trusted contacts."
			)
		case .invalidPeerIdentifier:
			return AirShipLocalization.string("Peer identifier cannot be empty.")
		case .syncFailed(let reason):
			return AirShipLocalization.string("Unable to sync trusted contacts: \(reason)")
		case .deletionFailed(let reason):
			return AirShipLocalization.string("Unable to delete trusted contacts: \(reason)")
		}
	}
}
