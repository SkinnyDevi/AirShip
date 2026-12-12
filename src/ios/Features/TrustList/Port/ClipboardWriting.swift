import AirShipDomain
import Foundation

@MainActor
public protocol ClipboardWriting: Sendable {
	func writePlainText(_ text: String)
}
