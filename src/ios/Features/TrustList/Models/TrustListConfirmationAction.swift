import Foundation

public enum TrustListConfirmationAction: Equatable, Sendable {
	case addUser(identifier: String, alias: String)
	case toggleTrust(PeerBridgeModel)

	public var title: String {
		switch self {
		case .addUser:
			return AirShipLocalization.string("Add User to Trust List")
		case .toggleTrust(let peer):
			return peer.isTrusted
				? AirShipLocalization.string("Remove from Trust List?")
				: AirShipLocalization.string("Add to Trust List?")
		}
	}

	public var message: String {
		switch self {
		case .addUser(let identifier, let alias):
			return AirShipLocalization.string("Add \(alias) (\(identifier)) to your trust list?")
		case .toggleTrust(let peer):
			if peer.isTrusted {
				return AirShipLocalization.string(
					"Incoming packages from \(peer.displayAlias) (\(peer.id)) will require manual approval."
				)
			}
			return AirShipLocalization.string(
				"Incoming packages from \(peer.displayAlias) (\(peer.id)) will be downloaded automatically."
			)
		}
	}

	public var confirmButtonTitle: String {
		switch self {
		case .addUser:
			return AirShipLocalization.string("Add User")
		case .toggleTrust(let peer):
			return peer.isTrusted
				? AirShipLocalization.string("Remove Trust")
				: AirShipLocalization.string("Trust")
		}
	}

	public var isDestructive: Bool {
		switch self {
		case .addUser:
			return false
		case .toggleTrust(let peer):
			return peer.isTrusted
		}
	}
}
