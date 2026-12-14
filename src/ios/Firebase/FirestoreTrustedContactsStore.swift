import AirShipDomain
@preconcurrency import FirebaseFirestore
import Foundation

private enum FirestoreTrustedContactsSchema {
	static let usersCollection = "users"
	static let trustedContactsSubcollection = "trustedContacts"

	static let peerIdentifierField = "peerIdentifier"
	static let displayAliasField = "displayAlias"
	static let deviceNameField = "deviceName"
	static let avatarEmojiField = "avatarEmoji"
	static let fingerprintHexField = "fingerprintHex"
	static let isTrustedField = "isTrusted"
	static let linkedUidField = "linkedUid"
	static let updatedAtField = "updatedAt"

	static let maxBatchDeleteCount = 450
}

private func buildTrustedContactPayload(from contact: TrustedContactRecord) -> [String: Any] {
	var payload: [String: Any] = [
		FirestoreTrustedContactsSchema.peerIdentifierField: contact.peerIdentifier,
		FirestoreTrustedContactsSchema.displayAliasField: contact.displayAlias,
		FirestoreTrustedContactsSchema.deviceNameField: contact.deviceName,
		FirestoreTrustedContactsSchema.avatarEmojiField: contact.avatarEmoji,
		FirestoreTrustedContactsSchema.fingerprintHexField: contact.fingerprintHex,
		FirestoreTrustedContactsSchema.isTrustedField: contact.isTrusted,
		FirestoreTrustedContactsSchema.updatedAtField: FieldValue.serverTimestamp(),
	]
	if let linkedUid = contact.linkedUid, !linkedUid.isEmpty {
		payload[FirestoreTrustedContactsSchema.linkedUidField] = linkedUid
	}
	return payload
}

private func decodeTrustedContact(from document: QueryDocumentSnapshot) -> TrustedContactRecord? {
	let data = document.data()
	let rawPeerId = data[FirestoreTrustedContactsSchema.peerIdentifierField] as? String
	let peerId = (rawPeerId?.isEmpty == false ? rawPeerId : nil) ?? document.documentID
	guard !peerId.isEmpty else { return nil }

	let rawAlias = data[FirestoreTrustedContactsSchema.displayAliasField] as? String
	let displayAlias = (rawAlias?.isEmpty == false ? rawAlias : nil) ?? peerId
	return TrustedContactRecord(
		peerIdentifier: peerId,
		displayAlias: displayAlias,
		deviceName: resolvedPeerDeviceName(
			data[FirestoreTrustedContactsSchema.deviceNameField] as? String
		),
		avatarEmoji: resolvedPeerAvatarEmoji(
			data[FirestoreTrustedContactsSchema.avatarEmojiField] as? String
		),
		fingerprintHex: data[FirestoreTrustedContactsSchema.fingerprintHexField] as? String ?? "",
		isTrusted: data[FirestoreTrustedContactsSchema.isTrustedField] as? Bool ?? true,
		linkedUid: data[FirestoreTrustedContactsSchema.linkedUidField] as? String
	)
}

private final class ListenerRegistrationBox: @unchecked Sendable {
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

public final class FirestoreTrustedContactsStore: TrustedContactsSyncing, @unchecked Sendable {
	private let firestore: Firestore

	public convenience init() {
		self.init(firestore: Firestore.firestore())
	}

	internal init(firestore: Firestore) {
		self.firestore = firestore
	}

	public func observeTrustedContacts(uid: String) -> AsyncStream<[TrustedContactRecord]> {
		let collection = trustedContactsCollection(uid: uid)
		let box = ListenerRegistrationBox()
		return AsyncStream { continuation in
			let registration = collection.addSnapshotListener { snapshot, error in
				guard error == nil, let snapshot else { return }
				let contacts = snapshot.documents.compactMap { decodeTrustedContact(from: $0) }
				continuation.yield(contacts)
			}

			box.store(registration)
			continuation.onTermination = { _ in
				box.remove()
			}
		}
	}

	public func upsertTrustedContact(uid: String, contact: TrustedContactRecord) async throws {
		let normalized = contact.normalized()
		guard !normalized.peerIdentifier.isEmpty else {
			throw TrustedContactsError.invalidPeerIdentifier
		}

		let docRef = trustedContactDocument(uid: uid, peerIdentifier: normalized.peerIdentifier)
		do {
			try await runFirebaseRequest {
				let payload = buildTrustedContactPayload(from: normalized)
				try await docRef.setData(payload, merge: true)
			}
		} catch let error as AuthError {
			throw error
		} catch let error as TrustedContactsError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw TrustedContactsError.syncFailed(error.localizedDescription)
		}
	}

	public func deleteTrustedContact(uid: String, peerIdentifier: String) async throws {
		let trimmedId = peerIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }
		let docRef = trustedContactDocument(uid: uid, peerIdentifier: trimmedId)
		do {
			try await runFirebaseRequest {
				try await docRef.delete()
			}
		} catch let error as AuthError {
			throw error
		} catch let error as TrustedContactsError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw TrustedContactsError.deletionFailed(error.localizedDescription)
		}
	}

	public func deleteAllTrustedContacts(uid: String) async throws {
		let collection = trustedContactsCollection(uid: uid)
		do {
			let documentIds = try await runFirebaseRequest {
				let snapshot = try await collection.getDocuments()
				return snapshot.documents.map(\.documentID)
			}
			guard !documentIds.isEmpty else { return }
			try await commitBatchDeletes(in: collection, documentIds: documentIds)
		} catch let error as AuthError {
			throw error
		} catch let error as TrustedContactsError {
			throw error
		} catch {
			if isFirebaseNetworkError(error) {
				throw AuthError.networkUnavailable
			}
			throw TrustedContactsError.deletionFailed(error.localizedDescription)
		}
	}

	private func commitBatchDeletes(
		in collection: CollectionReference,
		documentIds: [String]
	) async throws {
		let firestore = self.firestore
		let chunkSize = FirestoreTrustedContactsSchema.maxBatchDeleteCount
		var startIndex = 0
		while startIndex < documentIds.count {
			let endIndex = min(startIndex + chunkSize, documentIds.count)
			let chunkIds = Array(documentIds[startIndex..<endIndex])
			try await runFirebaseRequest {
				let batch = firestore.batch()
				for documentId in chunkIds {
					batch.deleteDocument(collection.document(documentId))
				}
				try await batch.commit()
			}
			startIndex = endIndex
		}
	}

	private func trustedContactsCollection(uid: String) -> CollectionReference {
		firestore
			.collection(FirestoreTrustedContactsSchema.usersCollection)
			.document(uid)
			.collection(FirestoreTrustedContactsSchema.trustedContactsSubcollection)
	}

	private func trustedContactDocument(uid: String, peerIdentifier: String) -> DocumentReference {
		trustedContactsCollection(uid: uid).document(peerIdentifier)
	}
}
