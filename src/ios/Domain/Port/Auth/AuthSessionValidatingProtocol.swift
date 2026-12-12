import Foundation

public protocol AuthSessionValidating: Sendable {
	@discardableResult
	func validateCurrentSession() async -> AuthSessionState
}
