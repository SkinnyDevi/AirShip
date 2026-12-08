import Foundation

public enum TrustListConfirmationAction: Equatable, Sendable {
	case addUser(identifier: String, alias: String)
	case toggleTrust(PeerBridgeModel)
	case removePeer(PeerBridgeModel)

	public var title: String {
		switch self {
		case .addUser:
			return "Add User to Trust List"
		case .toggleTrust(let peer):
			return peer.isTrusted ? "Remove Trust?" : "Trust This User?"
		case .removePeer:
			return "Remove User?"
		}
	}

	public var message: String {
		switch self {
		case .addUser(let identifier, let alias):
			return "Add \(alias) (\(identifier)) to your trust list?"
		case .toggleTrust(let peer):
			if peer.isTrusted {
				return
					"Incoming packages from \(peer.displayAlias) (\(peer.id)) will require manual approval."
			}
			return
				"Incoming packages from \(peer.displayAlias) (\(peer.id)) will be downloaded automatically."
		case .removePeer(let peer):
			return "Remove \(peer.displayAlias) (\(peer.id)) from your trust list?"
		}
	}

	public var confirmButtonTitle: String {
		switch self {
		case .addUser:
			return "Add User"
		case .toggleTrust(let peer):
			return peer.isTrusted ? "Remove Trust" : "Trust"
		case .removePeer:
			return "Remove"
		}
	}

	public var isDestructive: Bool {
		switch self {
		case .addUser:
			return false
		case .toggleTrust(let peer):
			return peer.isTrusted
		case .removePeer:
			return true
		}
	}
}
