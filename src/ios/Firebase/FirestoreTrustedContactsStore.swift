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
		
		do {
			let payload = buildTrustedContactPayload(from: normalized)
			try await trustedContactDocument(uid: uid, peerIdentifier: normalized.peerIdentifier)
				.setData(payload, merge: true)
		} catch let error as TrustedContactsError {
			throw error
		} catch {
			throw TrustedContactsError.syncFailed(error.localizedDescription)
		}
	}

	public func deleteTrustedContact(uid: String, peerIdentifier: String) async throws {
		let trimmedId = peerIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }
		do {
			try await trustedContactDocument(uid: uid, peerIdentifier: trimmedId).delete()
		} catch {
			throw TrustedContactsError.deletionFailed(error.localizedDescription)
		}
	}

	public func deleteAllTrustedContacts(uid: String) async throws {
		do {
			let snapshot = try await trustedContactsCollection(uid: uid).getDocuments()
			guard !snapshot.documents.isEmpty else { return }
			try await commitBatchDeletes(for: snapshot.documents)
		} catch {
			throw TrustedContactsError.deletionFailed(error.localizedDescription)
		}
	}

	private func commitBatchDeletes(for documents: [QueryDocumentSnapshot]) async throws {
		let chunkSize = FirestoreTrustedContactsSchema.maxBatchDeleteCount
		var startIndex = 0
		while startIndex < documents.count {
			let endIndex = min(startIndex + chunkSize, documents.count)
			let batch = firestore.batch()
			for document in documents[startIndex..<endIndex] {
				batch.deleteDocument(document.reference)
			}
			try await batch.commit()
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
