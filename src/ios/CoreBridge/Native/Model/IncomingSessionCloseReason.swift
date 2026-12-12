import Foundation

public enum IncomingSessionCloseReason: Equatable, Sendable {
	case finishedByReceiver
	case rejectedByReceiver
	case cancelledBySender
	case failedByRemote
}

public typealias IncomingSessionClosedHandler =
	@Sendable (
		_ packageId: String,
		_ senderAlias: String,
		_ reason: IncomingSessionCloseReason
	) -> Void
