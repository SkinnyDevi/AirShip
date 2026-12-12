import Foundation

public protocol PasswordResetSending: Sendable {
	func sendPasswordReset(email: String) async throws
}
