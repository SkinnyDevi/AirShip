import Foundation

@MainActor
public protocol ClipboardReading: Sendable {
	func readPlainText() -> String?
}
