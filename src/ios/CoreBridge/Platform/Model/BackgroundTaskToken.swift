import AirShipDomain
import Foundation

/// Token representing an active background task, which can be used to end the task when it is no longer needed.
public struct BackgroundTaskToken: Sendable, Equatable {
	public let rawIdentifier: Int

	public init(rawIdentifier: Int) {
		self.rawIdentifier = rawIdentifier
	}
}
