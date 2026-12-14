import AirShipDomain
@preconcurrency import FirebaseAuth
import Foundation

private let firebaseAuthErrorMap: [AuthErrorCode: AuthError] = [
	.invalidEmail: .invalidEmailFormat,
	.missingEmail: .emptyEmail,
	.wrongPassword: .invalidCredentials,
	.invalidCredential: .invalidCredentials,
	.userNotFound: .accountNotFound,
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
	if isFirebaseNetworkError(error) {
		return .networkUnavailable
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

private func isTerminalSessionInvalidationError(_ error: Error) -> Bool {
	let nsError = error as NSError
	guard nsError.domain == AuthErrorDomain,
		let code = AuthErrorCode(rawValue: nsError.code)
	else {
		return false
	}

	switch code {
	case .userNotFound, .userDisabled, .userTokenExpired, .invalidUserToken, .nullUser:
		return true
	default:
		return false
	}
}

private actor SessionValidationGate {
	private var inFlightTask: Task<AuthSessionState, Never>?

	func run(_ operation: @escaping @Sendable () async -> AuthSessionState) async -> AuthSessionState
	{
		if let existingTask = inFlightTask {
			return await existingTask.value
		}

		let task = Task {
			await operation()
		}
		inFlightTask = task
		let result = await task.value
		inFlightTask = nil
		return result
	}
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

public final class FirebaseAuthAdapter: AuthSessionProviding, AuthAuthenticating,
	AuthSessionValidating,
	@unchecked Sendable
{
	private let auth: Auth
	private let sessionProvider: InMemoryAuthSessionProvider
	private let accountCreationGate = AccountCreationGate()
	private let validationGate = SessionValidationGate()
	private var authStateHandle: AuthStateDidChangeListenerHandle?

	public convenience init() {
		self.init(auth: Auth.auth())
	}

	internal init(auth: Auth) {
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

	public func currentSession() -> AuthSessionState {
		sessionProvider.currentSession()
	}

	public func observeSession() -> AsyncStream<AuthSessionState> {
		sessionProvider.observeSession()
	}

	@discardableResult
	public func validateCurrentSession() async -> AuthSessionState {
		guard !accountCreationGate.shouldIgnoreAuthStateEvents() else {
			return sessionProvider.currentSession()
		}
		return await validationGate.run { [self] in
			await performSessionValidation()
		}
	}

	private func performSessionValidation() async -> AuthSessionState {
		guard !accountCreationGate.shouldIgnoreAuthStateEvents() else {
			return sessionProvider.currentSession()
		}
		guard let user = auth.currentUser else {
			updateSessionIfChanged(.signedOut)
			return .signedOut
		}

		do {
			try await runFirebaseRequest {
				try await user.reload()
			}
			guard !accountCreationGate.shouldIgnoreAuthStateEvents() else {
				return sessionProvider.currentSession()
			}
			let refreshedSession = mapFirebaseUserToSession(auth.currentUser)
			updateSessionIfChanged(refreshedSession)
			return refreshedSession
		} catch {
			if isTerminalSessionInvalidationError(error) || auth.currentUser == nil {
				try? auth.signOut()
				updateSessionIfChanged(.signedOut)
				return .signedOut
			}
			return sessionProvider.currentSession()
		}
	}

	private func updateSessionIfChanged(_ nextSession: AuthSessionState) {
		if sessionProvider.currentSession() != nextSession {
			sessionProvider.updateSession(nextSession)
		}
	}

	public func signIn(email: String, password: String) async throws -> AuthenticatedAccount {
		let auth = self.auth
		do {
			let account = try await runFirebaseRequest {
				let result = try await auth.signIn(withEmail: email, password: password)
				return mapFirebaseUserToAccount(result.user)
			}
			sessionProvider.updateSession(.signedIn(account))
			return account
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	public func createAccount(
		email: String,
		password: String,
		username: String
	) async throws -> AuthenticatedAccount {
		accountCreationGate.beginCreation()
		defer { accountCreationGate.endCreation() }

		let auth = self.auth
		do {
			let account = try await runFirebaseRequest {
				let result = try await auth.createUser(withEmail: email, password: password)
				try await applyDisplayName(username, to: result.user)
				return AuthenticatedAccount(
					uid: result.user.uid,
					email: result.user.email ?? email,
					displayName: username
				)
			}
			sessionProvider.updateSession(.signedIn(account))
			return account
		} catch {
			if let currentUser = auth.currentUser {
				sessionProvider.updateSession(mapFirebaseUserToSession(currentUser))
			}

			throw mapFirebaseAuthError(error)
		}
	}

	public func signOut() async throws {
		do {
			try auth.signOut()
			sessionProvider.updateSession(.signedOut)
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	public func sendPasswordReset(email: String) async throws {
		let normalizedEmail = try AuthValidation.validateAuthEmail(email).get()
		let auth = self.auth
		do {
			try await runFirebaseRequest {
				try await auth.sendPasswordReset(withEmail: normalizedEmail)
			}
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	public func changePassword(currentPassword: String, newPassword: String) async throws {
		let user = try requireCurrentFirebaseUser()
		try await reauthenticate(password: currentPassword)
		do {
			try await runFirebaseRequest {
				try await user.updatePassword(to: newPassword)
			}
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	public func reauthenticate(password: String) async throws {
		let user = try requireCurrentFirebaseUser()
		guard let currentEmail = user.email, !currentEmail.isEmpty else {
			throw AuthError.authenticationRequired
		}
		let credential = EmailAuthProvider.credential(withEmail: currentEmail, password: password)
		do {
			try await runFirebaseRequest {
				_ = try await user.reauthenticate(with: credential)
			}
		} catch {
			throw mapFirebaseAuthError(error)
		}
	}

	public func deleteAuthenticatedUser() async throws {
		let user = try requireCurrentFirebaseUser()
		do {
			try await runFirebaseRequest {
				try await user.delete()
			}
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
}

private func applyDisplayName(_ username: String, to user: User) async throws {
	let changeRequest = user.createProfileChangeRequest()
	changeRequest.displayName = username
	try await changeRequest.commitChanges()
}
