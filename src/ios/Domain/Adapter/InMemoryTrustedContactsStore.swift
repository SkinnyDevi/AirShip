import Foundation

public final class InMemoryTrustedContactsStore: TrustedContactsSyncing, @unchecked Sendable {
	private let lock = NSLock()
	private var contactsByUid: [String: [String: TrustedContactRecord]]
	private var continuationsByUid:
		[String: [UUID: AsyncStream<[TrustedContactRecord]>.Continuation]] =
			[:]
	private var simulatedError: Error?

	public init(initialContactsByUid: [String: [TrustedContactRecord]] = [:]) {
		self.contactsByUid = InMemoryTrustedContactsStore.normalizedContactsMap(
			from: initialContactsByUid)
	}

	public func setSimulatedError(_ error: Error?) {
		lock.withLock { simulatedError = error }
	}

	public func currentContacts(uid: String) -> [TrustedContactRecord] {
		lock.withLock { sortedContacts(contactsByUid[uid]) }
	}

	public func observeTrustedContacts(uid: String) -> AsyncStream<[TrustedContactRecord]> {
		let subscriptionId = UUID()
		let initialSnapshot = currentContacts(uid: uid)
		return AsyncStream { continuation in
			registerObserver(uid: uid, id: subscriptionId, continuation: continuation)
			continuation.yield(initialSnapshot)
			continuation.onTermination = { [weak self] _ in
				self?.removeObserver(uid: uid, id: subscriptionId)
			}
		}
	}

	public func upsertTrustedContact(uid: String, contact: TrustedContactRecord) async throws {
		try throwIfSimulatedError()
		let normalized = contact.normalized()
		guard !normalized.peerIdentifier.isEmpty else {
			throw TrustedContactsError.invalidPeerIdentifier
		}

		let (snapshot, observers) = lock.withLock {
			var accountContacts = contactsByUid[uid] ?? [:]
			accountContacts[normalized.peerIdentifier] = normalized
			contactsByUid[uid] = accountContacts
			return (sortedContacts(accountContacts), Array((continuationsByUid[uid] ?? [:]).values))
		}

		yieldSnapshot(snapshot, to: observers)
	}

	public func deleteTrustedContact(uid: String, peerIdentifier: String) async throws {
		try throwIfSimulatedError()
		let trimmedId = peerIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return }
		let (snapshot, observers) = lock.withLock {
			var accountContacts = contactsByUid[uid] ?? [:]
			accountContacts[trimmedId] = nil
			contactsByUid[uid] = accountContacts
			return (sortedContacts(accountContacts), Array((continuationsByUid[uid] ?? [:]).values))
		}

		yieldSnapshot(snapshot, to: observers)
	}

	public func deleteAllTrustedContacts(uid: String) async throws {
		try throwIfSimulatedError()
		let observers = lock.withLock {
			contactsByUid[uid] = nil
			return Array((continuationsByUid[uid] ?? [:]).values)
		}

		yieldSnapshot([], to: observers)
	}

	private func throwIfSimulatedError() throws {
		let pendingError = lock.withLock { simulatedError }
		if let pendingError {
			throw pendingError
		}
	}

	private func registerObserver(
		uid: String,
		id: UUID,
		continuation: AsyncStream<[TrustedContactRecord]>.Continuation
	) {
		lock.withLock {
			var uidObservers = continuationsByUid[uid] ?? [:]
			uidObservers[id] = continuation
			continuationsByUid[uid] = uidObservers
		}
	}

	private func removeObserver(uid: String, id: UUID) {
		lock.withLock {
			continuationsByUid[uid]?[id] = nil
		}
	}

	private func yieldSnapshot(
		_ snapshot: [TrustedContactRecord],
		to observers: [AsyncStream<[TrustedContactRecord]>.Continuation]
	) {
		for continuation in observers {
			continuation.yield(snapshot)
		}
	}

	private func sortedContacts(_ contactsById: [String: TrustedContactRecord]?)
		-> [TrustedContactRecord]
	{
		let contacts = contactsById?.values.map { $0 } ?? []
		return contacts.sorted { leftContact, rightContact in
			let aliasOrder = leftContact.displayAlias.localizedCaseInsensitiveCompare(
				rightContact.displayAlias
			)
			if aliasOrder != .orderedSame {
				return aliasOrder == .orderedAscending
			}

			return leftContact.peerIdentifier < rightContact.peerIdentifier
		}
	}

	private static func normalizedContactsMap(
		from initialContactsByUid: [String: [TrustedContactRecord]]
	) -> [String: [String: TrustedContactRecord]] {
		var result: [String: [String: TrustedContactRecord]] = [:]
		for (uid, records) in initialContactsByUid {
			var perPeer: [String: TrustedContactRecord] = [:]
			for record in records {
				let normalized = record.normalized()
				guard !normalized.peerIdentifier.isEmpty else { continue }
				perPeer[normalized.peerIdentifier] = normalized
			}

			result[uid] = perPeer
		}

		return result
	}
}
