import Foundation

public protocol AuthAuthenticating: PasswordResetSending {
	func signIn(email: String, password: String) async throws -> AuthenticatedAccount
	func createAccount(email: String, password: String, username: String) async throws
		-> AuthenticatedAccount
	func signOut() async throws
	func changePassword(currentPassword: String, newPassword: String) async throws
	func reauthenticate(password: String) async throws
	func deleteAuthenticatedUser() async throws
}
