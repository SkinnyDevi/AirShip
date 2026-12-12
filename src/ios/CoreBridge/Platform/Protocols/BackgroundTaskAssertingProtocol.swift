import AirShipDomain
import Foundation

/// Protocol defining the interface for asserting background tasks, which allows the application to
/// request additional time to complete work when the app is in the background.
public protocol BackgroundTaskAsserting: Sendable {
	/// Begins a background task with the given name.
	func begin(name: String) async -> BackgroundTaskToken
	/// Ends the background task with the given token.
	func end(_ token: BackgroundTaskToken) async
}
