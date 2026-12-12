import AirShipDomain
import Foundation

@MainActor
public protocol HapticFeedbackPlaying: Sendable {
	func playPackageReceivedFeedback()
}
