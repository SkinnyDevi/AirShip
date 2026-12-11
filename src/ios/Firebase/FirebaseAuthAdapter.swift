import AirShipKit
@preconcurrency import FirebaseAuth
import Foundation

private let firebaseAuthErrorMap: [AuthErrorCode: AuthError] = [
	.invalidEmail: .invalidEmailFormat,
	.missingEmail: .emptyEmail,
	.wrongPassword: .invalidCredentials,
	.invalidCredential: .invalidCredentials,
	.userNotFound: .invalidCredentials,
	.emailAlreadyInUse: .emailAlreadyInUse,
	.weakPassword: .weakPassword(minimumLength: AuthValidationDefaults.minimumPasswordLength),
	.requiresRecentLogin: .requiresRecentLogin,
	.tooManyRequests: .tooManyRequests,
	.networkError: .networkUnavailable,
]

private func mapFirebaseAuthError(_ error: Error) -> AuthError {
	if let existingAuthError = error as? AuthError {
		return existingAuthError
	}
	let nsError = error as NSError
	if nsError.domain == AuthErrorDomain,
		let code = AuthErrorCode(rawValue: nsError.code),
		let mapped = firebaseAuthErrorMap[code]
	{
		return mapped
	}
	return .operationFailed(error.localizedDescription)
}

private func mapPasswordResetFirebaseError(_ error: Error) -> AuthError? {
	let nsError = error as NSError
	if nsError.domain == AuthErrorDomain,
		AuthErrorCode(rawValue: nsError.code) == .userNotFound
	{
		return nil
	}

	return mapFirebaseAuthError(error)
}

private func mapFirebaseUserToAccount(_ user: User) -> AuthenticatedAccount {
	AuthenticatedAccount(
		uid: user.uid,
		email: user.email ?? "",
		displayName: user.displayName
	)
}

private func mapFirebaseUserToSession(_ user: User?) -> AuthSessionState {
	guard let user else { return .signedOut }
	return .signedIn(mapFirebaseUserToAccount(user))
}

private final class AccountCreationGate: @unchecked Sendable {
	private let lock = NSLock()
	private var isCreatingAccount = false

	func beginCreation() {
		lock.withLock { isCreatingAccount = true }
	}

	func endCreation() {
		lock.withLock { isCreatingAccount = false }
	}

	func shouldIgnoreAuthStateEvents() -> Bool {
		lock.withLock { isCreatingAccount }
	}
}

final class FirebaseAuthAdapter: AuthSessionProviding, AuthAuthenticating, @unchecked Sendable {
	private let auth: Auth
	private let sessionProvider: InMemoryAuthSessionProvider
	private let accountCreationGate = AccountCreationGate()
	private var authStateHandle: AuthStateDidChangeListenerHandle?

	init(auth: Auth = Auth.auth()) {
		self.auth = auth
		auth.useAppLanguage()
		self.sessionProvider = InMemoryAuthSessionProvider(
			initialSession: mapFirebaseUserToSession(auth.currentUser)
		)
		let provider = sessionProvider
		let creationGate = accountCreationGate
		self.authStateHandle = auth.addStateDidChangeListener { _, user in
			guard !creationGate.shouldIgnoreAuthStateEvents() else { return }
			provider.updateSession(mapFirebaseUserToSession(user))
		}
	}

	deinit {
		if let handle = authStateHandle {
			auth.removeStateDidChangeListener(handle)
		}
	}

	func currentSession() -> AuthSessionState {
		sessionProvider.currentSession()
	}

	func observeSession() -> AsyncStream<AuthSessionState> {
		sessionProvider.observeSession()
	}

	func signIn(email: String, password: String) async throws -> AuthenticatedAccount {
		do {
			let result = try await auth.signIn(withEmail: email, password: password)
			let account = mapFirebaseUserToAccount(result.user)
			sessionProvider.updateSession(.signedIn(account))
			return account
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	func createAccount(
		email: String,
		password: String,
		username: String
	) async throws -> AuthenticatedAccount {
		accountCreationGate.beginCreation()
		defer { accountCreationGate.endCreation() }

		do {
			let result = try await auth.createUser(withEmail: email, password: password)
			try await applyDisplayName(username, to: result.user)
			let account = AuthenticatedAccount(
				uid: result.user.uid,
				email: result.user.email ?? email,
				displayName: username
			)
			sessionProvider.updateSession(.signedIn(account))
			return account
		} catch {
			if let currentUser = auth.currentUser {
				sessionProvider.updateSession(mapFirebaseUserToSession(currentUser))
			}

			throw mapFirebaseAuthError(error)
		}
	}

	func signOut() async throws {
		do {
			try auth.signOut()
			sessionProvider.updateSession(.signedOut)
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	func sendPasswordReset(email: String) async throws {
		let normalizedEmail = try AuthValidation.validateAuthEmail(email).get()
		do {
			try await auth.sendPasswordReset(withEmail: normalizedEmail)
		} catch {
			if let mappedError = mapPasswordResetFirebaseError(error) {
				throw mappedError
			}
		}
	}

	func changePassword(currentPassword: String, newPassword: String) async throws {
		let user = try requireCurrentFirebaseUser()
		try await reauthenticate(password: currentPassword)
		do {
			try await user.updatePassword(to: newPassword)
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	func reauthenticate(password: String) async throws {
		let user = try requireCurrentFirebaseUser()
		guard let currentEmail = user.email, !currentEmail.isEmpty else {
			throw AuthError.authenticationRequired
		}
		let credential = EmailAuthProvider.credential(withEmail: currentEmail, password: password)
		do {
			_ = try await user.reauthenticate(with: credential)
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	func deleteAuthenticatedUser() async throws {
		let user = try requireCurrentFirebaseUser()
		do {
			try await user.delete()
			sessionProvider.updateSession(.signedOut)
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	private func requireCurrentFirebaseUser() throws -> User {
		guard let currentUser = auth.currentUser else {
			throw AuthError.authenticationRequired
		}
		return currentUser
	}

	private func applyDisplayName(_ username: String, to user: User) async throws {
		let changeRequest = user.createProfileChangeRequest()
		changeRequest.displayName = username
		try await changeRequest.commitChanges()
	}
}
