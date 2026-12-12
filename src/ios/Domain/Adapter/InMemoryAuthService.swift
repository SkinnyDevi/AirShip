import Foundation

private struct StoredAuthCredential {
	let password: String
	let account: AuthenticatedAccount
}

public final class InMemoryAuthService: AuthSessionProviding, AuthAuthenticating,
	@unchecked Sendable
{
	private let lock = NSLock()
	private let sessionProvider: InMemoryAuthSessionProvider
	private var credentialsByEmail: [String: StoredAuthCredential] = [:]
	private var configuredError: Error?
	private var requiresRecentLoginOnDelete = false
	private var hasRecentReauthentication = false
	private var passwordResetEmails: [String] = []
	private var deletedUids: [String] = []

	public init(
		seededAccounts: [SeededAuthAccount] = [],
		initialSession: AuthSessionState = .signedOut
	) {
		self.sessionProvider = InMemoryAuthSessionProvider(initialSession: initialSession)
		for seeded in seededAccounts {
			let normalizedEmail = seeded.email.trimmingCharacters(in: .whitespacesAndNewlines)
				.lowercased()

			credentialsByEmail[normalizedEmail] = StoredAuthCredential(
				password: seeded.password,
				account: seeded.account
			)
		}
	}

	public func currentSession() -> AuthSessionState {
		sessionProvider.currentSession()
	}

	public func observeSession() -> AsyncStream<AuthSessionState> {
		sessionProvider.observeSession()
	}

	public func signIn(email: String, password: String) async throws -> AuthenticatedAccount {
		try throwIfConfiguredError()
		let normalizedEmail = try AuthValidation.validateAuthEmail(email).get()
		let validPassword = try AuthValidation.validateAuthPassword(
			password, enforceMinimumLength: false
		).get()
		let matchedAccount = try verifyCredentials(email: normalizedEmail, password: validPassword)

		lock.withLock { hasRecentReauthentication = true }
		sessionProvider.updateSession(.signedIn(matchedAccount))
		return matchedAccount
	}

	public func createAccount(
		email: String,
		password: String,
		username: String
	) async throws -> AuthenticatedAccount {
		try throwIfConfiguredError()
		let normalizedEmail = try AuthValidation.validateAuthEmail(email).get()
		let validPassword = try AuthValidation.validateAuthPassword(
			password, enforceMinimumLength: true
		).get()
		let validUsername = try AuthValidation.validateAuthUsername(username).get()
		let created = try registerCredential(
			email: normalizedEmail, password: validPassword, username: validUsername)

		lock.withLock { hasRecentReauthentication = true }
		sessionProvider.updateSession(.signedIn(created))
		return created
	}

	public func signOut() async throws {
		try throwIfConfiguredError()
		lock.withLock { hasRecentReauthentication = false }
		sessionProvider.updateSession(.signedOut)
	}

	public func sendPasswordReset(email: String) async throws {
		try throwIfConfiguredError()
		let normalizedEmail = try AuthValidation.validateAuthEmail(email).get()
		try ensureAccountExists(for: normalizedEmail)

		lock.withLock {
			passwordResetEmails.append(normalizedEmail)
		}
	}

	public func changePassword(currentPassword: String, newPassword: String) async throws {
		try throwIfConfiguredError()
		let account = try currentAuthenticatedAccount()
		let validCurrentPassword = try AuthValidation.validateAuthPassword(
			currentPassword, enforceMinimumLength: false
		).get()
		let validNewPassword = try AuthValidation.validateAuthPassword(
			newPassword, enforceMinimumLength: true
		).get()

		_ = try verifyCredentials(email: account.email.lowercased(), password: validCurrentPassword)
		updateStoredPassword(email: account.email.lowercased(), newPassword: validNewPassword)
	}

	public func reauthenticate(password: String) async throws {
		try throwIfConfiguredError()
		let account = try currentAuthenticatedAccount()
		let validPassword = try AuthValidation.validateAuthPassword(
			password, enforceMinimumLength: false
		).get()

		_ = try verifyCredentials(email: account.email.lowercased(), password: validPassword)
		lock.withLock { hasRecentReauthentication = true }
	}

	public func deleteAuthenticatedUser() async throws {
		try throwIfConfiguredError()
		let account = try currentAuthenticatedAccount()
		try ensureDeleteReauthenticationIfNeeded()
		removeStoredAccount(account)
		sessionProvider.updateSession(.signedOut)
	}

	/// Test inspection and fault-injection helpers.
	/// - error: If set, all subsequent calls to the service will throw this error until it is cleared.
	public func setConfiguredError(_ error: Error?) {
		lock.withLock { configuredError = error }
	}

	public func setRequiresRecentLoginOnDelete(_ required: Bool) {
		lock.withLock {
			requiresRecentLoginOnDelete = required

			if required {
				hasRecentReauthentication = false
			}
		}
	}

	public func recordedPasswordResetEmails() -> [String] {
		lock.withLock { passwordResetEmails }
	}

	public func recordedDeletedUids() -> [String] {
		lock.withLock { deletedUids }
	}

	private func throwIfConfiguredError() throws {
		let pendingError = lock.withLock { configuredError }
		if let pendingError {
			throw pendingError
		}
	}

	private func currentAuthenticatedAccount() throws -> AuthenticatedAccount {
		guard case .signedIn(let account) = sessionProvider.currentSession() else {
			throw AuthError.authenticationRequired
		}

		return account
	}

	private func ensureAccountExists(for email: String) throws {
		try lock.withLock {
			guard credentialsByEmail[email] != nil else {
				throw AuthError.accountNotFound
			}
		}
	}

	private func verifyCredentials(email: String, password: String) throws -> AuthenticatedAccount {
		try lock.withLock {
			guard let stored = credentialsByEmail[email] else {
				throw AuthError.accountNotFound
			}
			
			guard stored.password == password else {
				throw AuthError.invalidCredentials
			}

			return stored.account
		}
	}

	private func registerCredential(
		email: String,
		password: String,
		username: String
	) throws -> AuthenticatedAccount {
		try lock.withLock {
			guard credentialsByEmail[email] == nil else {
				throw AuthError.emailAlreadyInUse
			}

			let account = AuthenticatedAccount(
				uid: "inmemory-\(UUID().uuidString)",
				email: email,
				displayName: username
			)

			credentialsByEmail[email] = StoredAuthCredential(password: password, account: account)
			return account
		}
	}

	private func ensureDeleteReauthenticationIfNeeded() throws {
		try lock.withLock {
			if requiresRecentLoginOnDelete, !hasRecentReauthentication {
				throw AuthError.requiresRecentLogin
			}
		}
	}

	private func removeStoredAccount(_ account: AuthenticatedAccount) {
		lock.withLock {
			credentialsByEmail.removeValue(forKey: account.email.lowercased())
			deletedUids.append(account.uid)
			hasRecentReauthentication = false
		}
	}

	private func updateStoredPassword(email: String, newPassword: String) {
		lock.withLock {
			guard let existing = credentialsByEmail[email] else { return }
			credentialsByEmail[email] = StoredAuthCredential(
				password: newPassword,
				account: existing.account
			)

			hasRecentReauthentication = true
		}
	}
}
