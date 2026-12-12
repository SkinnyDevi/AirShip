import Foundation

public protocol AuthSessionProviding: Sendable {
	func currentSession() -> AuthSessionState
	func observeSession() -> AsyncStream<AuthSessionState>
}
