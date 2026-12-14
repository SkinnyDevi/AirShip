import AirShipDomain
@preconcurrency import FirebaseFirestore
import Foundation

private enum FirestoreDeviceRegistrySchema {
	static let usersCollection = "users"
	static let devicesSubcollection = "devices"
	static let peerDirectoryCollection = "peerDirectory"

	static let userNameIdField = "userNameId"
	static let deviceNameField = "deviceName"
	static let displayAliasField = "displayAlias"
	static let avatarEmojiField = "avatarEmoji"
	static let fingerprintHexField = "fingerprintHex"
	static let publicKeyBase64Field = "publicKeyBase64"
	static let platformField = "platform"
	static let ownerUidField = "ownerUid"
	static let updatedAtField = "updatedAt"
}

private func buildDeviceDocumentPayload(from record: RegisteredDeviceRecord) -> [String: Any] {
	return [
		FirestoreDeviceRegistrySchema.userNameIdField: record.userNameId,
		FirestoreDeviceRegistrySchema.deviceNameField: record.deviceName,
		FirestoreDeviceRegistrySchema.displayAliasField: record.displayAlias,
		FirestoreDeviceRegistrySchema.avatarEmojiField: record.avatarEmoji,
		FirestoreDeviceRegistrySchema.fingerprintHexField: record.fingerprintHex,
		FirestoreDeviceRegistrySchema.publicKeyBase64Field: record.publicKeyBase64,
		FirestoreDeviceRegistrySchema.platformField: record.platform,
		FirestoreDeviceRegistrySchema.updatedAtField: FieldValue.serverTimestamp(),
	]
}

private func buildDirectoryDocumentPayload(
	from record: RegisteredDeviceRecord,
	ownerUid: String
) -> [String: Any] {
	return [
		FirestoreDeviceRegistrySchema.ownerUidField: ownerUid,
		FirestoreDeviceRegistrySchema.userNameIdField: record.userNameId,
		FirestoreDeviceRegistrySchema.displayAliasField: record.displayAlias,
		FirestoreDeviceRegistrySchema.deviceNameField: record.deviceName,
		FirestoreDeviceRegistrySchema.avatarEmojiField: record.avatarEmoji,
		FirestoreDeviceRegistrySchema.fingerprintHexField: record.fingerprintHex,
		FirestoreDeviceRegistrySchema.updatedAtField: FieldValue.serverTimestamp(),
	]
}

private func decodeRegisteredDevice(
	from document: QueryDocumentSnapshot,
	ownerUid: String
) -> RegisteredDeviceRecord? {
	let data = document.data()
	let userNameId =
		data[FirestoreDeviceRegistrySchema.userNameIdField] as? String ?? document.documentID
	guard !userNameId.isEmpty else { return nil }
	return RegisteredDeviceRecord(
		userNameId: userNameId,
		deviceName: data[FirestoreDeviceRegistrySchema.deviceNameField] as? String ?? "",
		displayAlias: data[FirestoreDeviceRegistrySchema.displayAliasField] as? String ?? userNameId,
		avatarEmoji: resolvedPeerAvatarEmoji(
			data[FirestoreDeviceRegistrySchema.avatarEmojiField] as? String
		),
		fingerprintHex: data[FirestoreDeviceRegistrySchema.fingerprintHexField] as? String ?? "",
		publicKeyBase64: data[FirestoreDeviceRegistrySchema.publicKeyBase64Field] as? String ?? "",
		platform: data[FirestoreDeviceRegistrySchema.platformField] as? String ?? "ios",
		ownerUid: ownerUid
	)
}

private func decodePeerDirectoryEntry(
	from snapshot: DocumentSnapshot
) -> PeerDirectoryEntry? {
	guard snapshot.exists, let data = snapshot.data() else { return nil }
	let ownerUid = data[FirestoreDeviceRegistrySchema.ownerUidField] as? String ?? ""
	let userNameId =
		data[FirestoreDeviceRegistrySchema.userNameIdField] as? String ?? snapshot.documentID
	let fingerprintHex = data[FirestoreDeviceRegistrySchema.fingerprintHexField] as? String ?? ""
	guard !ownerUid.isEmpty, !userNameId.isEmpty, !fingerprintHex.isEmpty else {
		return nil
	}
	return PeerDirectoryEntry(
		ownerUid: ownerUid,
		userNameId: userNameId,
		displayAlias: data[FirestoreDeviceRegistrySchema.displayAliasField] as? String ?? userNameId,
		deviceName: data[FirestoreDeviceRegistrySchema.deviceNameField] as? String ?? "",
		avatarEmoji: resolvedPeerAvatarEmoji(
			data[FirestoreDeviceRegistrySchema.avatarEmojiField] as? String
		),
		fingerprintHex: fingerprintHex
	)
}

public final class FirestoreDeviceRegistry: DeviceRegistrySyncing, PeerDirectoryLookingUp,
	@unchecked Sendable
{
	private let firestore: Firestore
	private let authSessionProvider: any AuthSessionProviding

	public convenience init(authSessionProvider: any AuthSessionProviding) {
		self.init(firestore: Firestore.firestore(), authSessionProvider: authSessionProvider)
	}

	internal init(
		firestore: Firestore,
		authSessionProvider: any AuthSessionProviding
	) {
		self.firestore = firestore
		self.authSessionProvider = authSessionProvider
	}

	public func registerOrUpdateCurrentDevice(_ record: RegisteredDeviceRecord) async throws {
		do {
			let account = try requireSignedInAccount()
			let firestore = self.firestore
			let deviceRef = deviceDocument(uid: account.uid, userNameId: record.userNameId)
			let directoryRef = directoryDocument(userNameId: record.userNameId)
			try await runFirebaseRequest {
				let batch = firestore.batch()
				batch.setData(
					buildDeviceDocumentPayload(from: record),
					forDocument: deviceRef,
					merge: true
				)
				batch.setData(
					buildDirectoryDocumentPayload(from: record, ownerUid: account.uid),
					forDocument: directoryRef,
					merge: true
				)
				try await batch.commit()
			}
		} catch let error as AuthError {
			throw error
		} catch let error as DeviceRegistryError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw DeviceRegistryError.syncFailed(error.localizedDescription)
		}
	}

	public func fetchAccountDevices() async throws -> [RegisteredDeviceRecord] {
		do {
			let account = try requireSignedInAccount()
			let collection = devicesCollection(uid: account.uid)
			return try await runFirebaseRequest {
				let snapshot = try await collection.getDocuments()
				return snapshot.documents.compactMap {
					decodeRegisteredDevice(from: $0, ownerUid: account.uid)
				}
			}
		} catch let error as AuthError {
			throw error
		} catch let error as DeviceRegistryError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw DeviceRegistryError.syncFailed(error.localizedDescription)
		}
	}

	public func removeDevice(userNameId: String) async throws {
		let trimmedId = userNameId.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }

		do {
			let account = try requireSignedInAccount()
			let docRef = deviceDocument(uid: account.uid, userNameId: trimmedId)
			try await runFirebaseRequest {
				try await docRef.delete()
			}
			await deleteOwnedPeerDirectoryEntrySafely(uid: account.uid, userNameId: trimmedId)
		} catch let error as AuthError {
			throw error
		} catch let error as DeviceRegistryError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw DeviceRegistryError.deletionFailed(error.localizedDescription)
		}
	}

	public func deleteAllAccountDevices() async throws {
		do {
			let account = try requireSignedInAccount()
			let collection = devicesCollection(uid: account.uid)
			let entries = try await runFirebaseRequest {
				let snapshot = try await collection.getDocuments()
				return snapshot.documents.map { document in
					let userNameId =
						document.data()[FirestoreDeviceRegistrySchema.userNameIdField] as? String
						?? document.documentID
					return (documentId: document.documentID, userNameId: userNameId)
				}
			}
			guard !entries.isEmpty else { return }

			for entry in entries {
				await deleteOwnedPeerDirectoryEntrySafely(uid: account.uid, userNameId: entry.userNameId)
			}

			let firestore = self.firestore
			try await runFirebaseRequest {
				let batch = firestore.batch()
				for entry in entries {
					batch.deleteDocument(collection.document(entry.documentId))
				}
				try await batch.commit()
			}
		} catch let error as AuthError {
			throw error
		} catch let error as DeviceRegistryError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw DeviceRegistryError.deletionFailed(error.localizedDescription)
		}
	}

	private func deleteOwnedPeerDirectoryEntrySafely(uid: String, userNameId: String) async {
		let trimmedId = userNameId.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }
		do {
			let directoryRef = directoryDocument(userNameId: trimmedId)
			try await runFirebaseRequest {
				let snapshot = try await directoryRef.getDocument()
				guard snapshot.exists,
					let ownerUid = snapshot.data()?[FirestoreDeviceRegistrySchema.ownerUidField] as? String,
					ownerUid == uid
				else {
					return
				}
				try await directoryRef.delete()
			}
		} catch {
		}
	}

	public func lookupPeer(userNameId: String) async throws -> PeerDirectoryEntry? {
		let trimmedId = userNameId.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return nil }

		do {
			_ = try requireSignedInAccount()
			let primaryRef = directoryDocument(userNameId: trimmedId)
			let uppercasedId = trimmedId.uppercased()
			let fallbackRef = uppercasedId != trimmedId ? directoryDocument(userNameId: uppercasedId) : nil
			return try await runFirebaseRequest {
				let snapshot = try await primaryRef.getDocument()
				if let entry = decodePeerDirectoryEntry(from: snapshot) {
					return entry
				}

				guard let fallbackRef else { return nil }
				let uppercasedSnapshot = try await fallbackRef.getDocument()
				return decodePeerDirectoryEntry(from: uppercasedSnapshot)
			}
		} catch let error as AuthError {
			throw error
		} catch let error as DeviceRegistryError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw DeviceRegistryError.lookupFailed(error.localizedDescription)
		}
	}

	private func requireSignedInAccount() throws -> AuthenticatedAccount {
		guard case .signedIn(let account) = authSessionProvider.currentSession() else {
			throw DeviceRegistryError.authenticationRequired
		}
		return account
	}

	private func devicesCollection(uid: String) -> CollectionReference {
		firestore
			.collection(FirestoreDeviceRegistrySchema.usersCollection)
			.document(uid)
			.collection(FirestoreDeviceRegistrySchema.devicesSubcollection)
	}

	private func deviceDocument(uid: String, userNameId: String) -> DocumentReference {
		devicesCollection(uid: uid).document(userNameId)
	}

	private func directoryDocument(userNameId: String) -> DocumentReference {
		firestore
			.collection(FirestoreDeviceRegistrySchema.peerDirectoryCollection)
			.document(userNameId)
	}
}
