import AirShipDomain
@preconcurrency import FirebaseFirestore
import Foundation

private enum FirestoreUserDocumentSchema {
	static let usersCollection = "users"
	static let usernameField = "username"
	static let emailField = "email"
	static let avatarEmojiField = "avatarEmoji"
	static let createdAtField = "createdAt"
	static let updatedAtField = "updatedAt"
}

private func resolvedFallbackUsername(
	account: AuthenticatedAccount,
	defaultUsernameProvider: @Sendable () -> String
) -> String {
	if let displayName = account.displayName?.trimmingCharacters(in: .whitespacesAndNewlines),
		!displayName.isEmpty
	{
		return displayName
	}

	let fallback = defaultUsernameProvider().trimmingCharacters(in: .whitespacesAndNewlines)
	return fallback.isEmpty ? "AirShipPeer" : fallback
}

private func decodeUserProfile(
	from data: [String: Any],
	account: AuthenticatedAccount,
	defaultUsernameProvider: @Sendable () -> String
) -> UserAccountProfile {
	let rawUsername = data[FirestoreUserDocumentSchema.usernameField] as? String ?? ""
	let rawEmail = data[FirestoreUserDocumentSchema.emailField] as? String ?? ""
	let rawEmoji = data[FirestoreUserDocumentSchema.avatarEmojiField] as? String ?? ""
	let username =
		rawUsername.isEmpty
		? resolvedFallbackUsername(account: account, defaultUsernameProvider: defaultUsernameProvider)
		: rawUsername
	let email = rawEmail.isEmpty ? account.email : rawEmail
	let emoji = rawEmoji.isEmpty ? UserAccountDefaults.defaultAvatarEmoji : rawEmoji
	return UserAccountProfile(username: username, email: email, avatarEmoji: emoji)
}

private func mapFirestorePersistenceError(_ error: Error) -> Error {
	if error is AuthError || error is UserAccountValidationError || error is UserAccountStorageError {
		return error
	}
	if isFirebaseNetworkError(error) {
		return AuthError.networkUnavailable
	}
	return UserAccountStorageError.persistenceFailed(error.localizedDescription)
}

private func mapFirestoreDeletionError(_ error: Error) -> Error {
	if error is AuthError || error is UserAccountStorageError {
		return error
	}
	if isFirebaseNetworkError(error) {
		return AuthError.networkUnavailable
	}
	return UserAccountStorageError.accountDeletionFailed(error.localizedDescription)
}

private final class UserDocumentListenerBox: @unchecked Sendable {
	private let lock = NSLock()
	private var registration: (any ListenerRegistration)?

	func store(_ registration: any ListenerRegistration) {
		lock.withLock { self.registration = registration }
	}

	func remove() {
		let activeRegistration = lock.withLock { () -> (any ListenerRegistration)? in
			let current = registration
			registration = nil
			return current
		}
		activeRegistration?.remove()
	}
}

public final class FirestoreUserAccountStore: UserProfilePort, AccountDocumentExistenceObserving,
	@unchecked Sendable
{
	private let firestore: Firestore
	private let authSessionProvider: any AuthSessionProviding
	private let sessionValidator: (any AuthSessionValidating)?
	private let defaultUsernameProvider: @Sendable () -> String

	public convenience init(
		authSessionProvider: any AuthSessionProviding,
		sessionValidator: (any AuthSessionValidating)? = nil,
		defaultUsernameProvider: @escaping @Sendable () -> String
	) {
		self.init(
			firestore: Firestore.firestore(),
			authSessionProvider: authSessionProvider,
			sessionValidator: sessionValidator,
			defaultUsernameProvider: defaultUsernameProvider
		)
	}

	internal init(
		firestore: Firestore,
		authSessionProvider: any AuthSessionProviding,
		sessionValidator: (any AuthSessionValidating)? = nil,
		defaultUsernameProvider: @escaping @Sendable () -> String
	) {
		self.firestore = firestore
		self.authSessionProvider = authSessionProvider
		self.sessionValidator = sessionValidator
		self.defaultUsernameProvider = defaultUsernameProvider
	}

	public func observeAccountDocumentExistence(uid: String) -> AsyncStream<RemoteUserDocumentState> {
		let docRef = userDocument(for: uid)
		let box = UserDocumentListenerBox()
		return AsyncStream { continuation in
			let registration = docRef.addSnapshotListener(includeMetadataChanges: true) {
				snapshot, error in
				if let error {
					let nsError = error as NSError
					if nsError.domain == FirestoreErrorDomain,
						let code = FirestoreErrorCode.Code(rawValue: nsError.code),
						code == .permissionDenied || code == .unauthenticated
					{
						continuation.yield(.accessDenied)
					}
					return
				}

				guard let snapshot else { return }
				if snapshot.exists {
					continuation.yield(.exists)
				} else if !snapshot.metadata.isFromCache {
					continuation.yield(.missingFromServer)
				}
			}

			box.store(registration)
			continuation.onTermination = { _ in
				box.remove()
			}
		}
	}

	public func fetchCurrentProfile() async throws -> UserAccountProfile {
		do {
			let account = try requireSignedInAccount()
			let docRef = userDocument(for: account.uid)
			let defaultProvider = defaultUsernameProvider
			let decodedProfile: UserAccountProfile? = try await runFirebaseRequest {
				let snapshot = try await docRef.getDocument()
				guard snapshot.exists, let documentData = snapshot.data() else {
					return nil
				}
				return decodeUserProfile(
					from: documentData,
					account: account,
					defaultUsernameProvider: defaultProvider
				)
			}
			if let decodedProfile {
				return decodedProfile
			}

			if let sessionValidator {
				let validatedSession = await sessionValidator.validateCurrentSession()
				guard case .signedIn(let activeAccount) = validatedSession,
					activeAccount.uid == account.uid
				else {
					throw AuthError.authenticationRequired
				}
			}

			return try await bootstrapUserDocument(for: account)
		} catch {
			throw mapFirestorePersistenceError(error)
		}
	}

	public func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		do {
			let account = try requireSignedInAccount()
			let validated = try validateAccountUsername(updatedUsername).get()
			let current = try await fetchCurrentProfile()
			try await mergeUserFields(
				uid: account.uid,
				fields: [
					FirestoreUserDocumentSchema.usernameField: validated,
					FirestoreUserDocumentSchema.emailField: account.email.isEmpty
						? current.email : account.email,
				]
			)
			return current.updatingUsername(validated)
		} catch {
			throw mapFirestorePersistenceError(error)
		}
	}

	public func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		do {
			let account = try requireSignedInAccount()
			let validated = try validateAvatarEmoji(updatedEmoji).get()
			let current = try await fetchCurrentProfile()
			try await mergeUserFields(
				uid: account.uid,
				fields: [FirestoreUserDocumentSchema.avatarEmojiField: validated]
			)
			return current.updatingAvatarEmoji(validated)
		} catch {
			throw mapFirestorePersistenceError(error)
		}
	}

	public func deleteAccount() async throws {
		do {
			let account = try requireSignedInAccount()
			let docRef = userDocument(for: account.uid)
			try await runFirebaseRequest {
				try await docRef.delete()
			}
		} catch {
			throw mapFirestoreDeletionError(error)
		}
	}

	private func requireSignedInAccount() throws -> AuthenticatedAccount {
		guard case .signedIn(let account) = authSessionProvider.currentSession() else {
			throw AuthError.authenticationRequired
		}
		return account
	}

	private func userDocument(for uid: String) -> DocumentReference {
		firestore.collection(FirestoreUserDocumentSchema.usersCollection).document(uid)
	}

	private func bootstrapUserDocument(for account: AuthenticatedAccount) async throws
		-> UserAccountProfile
	{
		let initialProfile = UserAccountProfile(
			username: resolvedFallbackUsername(
				account: account,
				defaultUsernameProvider: defaultUsernameProvider
			),
			email: account.email,
			avatarEmoji: UserAccountDefaults.defaultAvatarEmoji
		)
		let docRef = userDocument(for: account.uid)
		try await runFirebaseRequest {
			let payload: [String: Any] = [
				FirestoreUserDocumentSchema.usernameField: initialProfile.username,
				FirestoreUserDocumentSchema.emailField: initialProfile.email,
				FirestoreUserDocumentSchema.avatarEmojiField: initialProfile.avatarEmoji,
				FirestoreUserDocumentSchema.createdAtField: FieldValue.serverTimestamp(),
				FirestoreUserDocumentSchema.updatedAtField: FieldValue.serverTimestamp(),
			]
			try await docRef.setData(payload, merge: true)
		}
		return initialProfile
	}

	private func mergeUserFields(uid: String, fields: [String: String]) async throws {
		let docRef = userDocument(for: uid)
		try await runFirebaseRequest {
			var payload: [String: Any] = fields
			payload[FirestoreUserDocumentSchema.updatedAtField] = FieldValue.serverTimestamp()
			try await docRef.setData(payload, merge: true)
		}
	}
}
