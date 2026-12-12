import Foundation

public protocol PeerDirectoryLookingUp: Sendable {
	func lookupPeer(userNameId: String) async throws -> PeerDirectoryEntry?
}
