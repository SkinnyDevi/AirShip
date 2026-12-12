import Foundation

public protocol AuthSessionProviding: Sendable {
	func currentSession() -> AuthSessionState
	func observeSession() -> AsyncStream<AuthSessionState>
}

public protocol AuthSessionValidating: Sendable {
	@discardableResult
	func validateCurrentSession() async -> AuthSessionState
}

public enum RemoteUserDocumentState: Equatable, Sendable {
	case exists
	case missingFromServer
	case accessDenied
}

public protocol AccountDocumentExistenceObserving: Sendable {
	func observeAccountDocumentExistence(uid: String) -> AsyncStream<RemoteUserDocumentState>
}

public protocol PasswordResetSending: Sendable {
	func sendPasswordReset(email: String) async throws
}

public protocol EmailDomainValidating: Sendable {
	func ensureDomainCanReceiveEmail(for normalizedEmail: String) async throws
}

public protocol AuthAuthenticating: PasswordResetSending {
	func signIn(email: String, password: String) async throws -> AuthenticatedAccount
	func createAccount(email: String, password: String, username: String) async throws
		-> AuthenticatedAccount
	func signOut() async throws
	func changePassword(currentPassword: String, newPassword: String) async throws
	func reauthenticate(password: String) async throws
	func deleteAuthenticatedUser() async throws
}
