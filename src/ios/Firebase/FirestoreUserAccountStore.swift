import AirShipKit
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
	return UserAccountStorageError.persistenceFailed(error.localizedDescription)
}

private func mapFirestoreDeletionError(_ error: Error) -> Error {
	if error is AuthError || error is UserAccountStorageError {
		return error
	}
	return UserAccountStorageError.accountDeletionFailed(error.localizedDescription)
}

final class FirestoreUserAccountStore: UserAccountStoring, @unchecked Sendable {
	private let firestore: Firestore
	private let authSessionProvider: any AuthSessionProviding
	private let defaultUsernameProvider: @Sendable () -> String

	init(
		firestore: Firestore = Firestore.firestore(),
		authSessionProvider: any AuthSessionProviding,
		defaultUsernameProvider: @escaping @Sendable () -> String
	) {
		self.firestore = firestore
		self.authSessionProvider = authSessionProvider
		self.defaultUsernameProvider = defaultUsernameProvider
	}

	func fetchCurrentProfile() async throws -> UserAccountProfile {
		do {
			let account = try requireSignedInAccount()
			let snapshot = try await userDocument(for: account.uid).getDocument()
			guard snapshot.exists, let documentData = snapshot.data() else {
				return try await bootstrapUserDocument(for: account)
			}
			return decodeUserProfile(
				from: documentData,
				account: account,
				defaultUsernameProvider: defaultUsernameProvider
			)
		} catch {
			throw mapFirestorePersistenceError(error)
		}
	}

	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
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

	func updateEmail(_ updatedEmail: String) async throws -> UserAccountProfile {
		do {
			let account = try requireSignedInAccount()
			let validated = try validateAccountEmail(updatedEmail).get()
			let current = try await fetchCurrentProfile()
			try await mergeUserFields(
				uid: account.uid,
				fields: [FirestoreUserDocumentSchema.emailField: validated]
			)
			return current.updatingEmail(validated)
		} catch {
			throw mapFirestorePersistenceError(error)
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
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

	func deleteAccount() async throws {
		do {
			let account = try requireSignedInAccount()
			try await userDocument(for: account.uid).delete()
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
		let payload: [String: Any] = [
			FirestoreUserDocumentSchema.usernameField: initialProfile.username,
			FirestoreUserDocumentSchema.emailField: initialProfile.email,
			FirestoreUserDocumentSchema.avatarEmojiField: initialProfile.avatarEmoji,
			FirestoreUserDocumentSchema.createdAtField: FieldValue.serverTimestamp(),
			FirestoreUserDocumentSchema.updatedAtField: FieldValue.serverTimestamp(),
		]
		try await userDocument(for: account.uid).setData(payload, merge: true)
		return initialProfile
	}

	private func mergeUserFields(uid: String, fields: [String: Any]) async throws {
		var payload = fields
		payload[FirestoreUserDocumentSchema.updatedAtField] = FieldValue.serverTimestamp()
		try await userDocument(for: uid).setData(payload, merge: true)
	}
}
