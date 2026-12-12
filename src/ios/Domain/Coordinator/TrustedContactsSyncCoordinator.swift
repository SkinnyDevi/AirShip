import Foundation

private let placeholderFingerprintHex = String(repeating: "0", count: 64)

public actor TrustedContactsSyncCoordinator: TrustedContactsAccountManaging {
	private let identityPort: any LocalIdentityPort
	private let peerDirectoryPort: any PeerDirectoryPort
	private let authSessionProvider: any AuthSessionProviding
	private let trustedContactsStore: any TrustedContactsSyncing
	private var onContactsReconciled: @Sendable () async -> Void

	private var remoteContactsTask: Task<Void, Never>?
	private var activeSyncedUid: String?
	private var isObservingSession = false

	public init(
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: any PeerDirectoryPort,
		authSessionProvider: any AuthSessionProviding,
		trustedContactsStore: any TrustedContactsSyncing,
		onContactsReconciled: @escaping @Sendable () async -> Void = {}
	) {
		self.identityPort = identityPort
		self.peerDirectoryPort = peerDirectoryPort
		self.authSessionProvider = authSessionProvider
		self.trustedContactsStore = trustedContactsStore
		self.onContactsReconciled = onContactsReconciled
	}

	public func setOnContactsReconciled(_ handler: @escaping @Sendable () async -> Void) {
		onContactsReconciled = handler
	}

	public func startObservingAuthSession() async {
		guard !isObservingSession else { return }
		isObservingSession = true
		defer {
			isObservingSession = false
			cancelRemoteListener()
		}

		await handleSessionState(authSessionProvider.currentSession())
		for await session in authSessionProvider.observeSession() {
			guard !Task.isCancelled else { break }
			await handleSessionState(session)
		}
	}

	public func stopObserving() {
		cancelRemoteListener()
	}

	public func syncUpsertContact(_ contact: TrustedContactRecord) async throws {
		let account = try requireSignedInAccount()
		try await trustedContactsStore.upsertTrustedContact(
			uid: account.uid,
			contact: contact.normalized()
		)
	}

	public func syncDeleteContact(peerIdentifier: String) async throws {
		let account = try requireSignedInAccount()
		try await trustedContactsStore.deleteTrustedContact(
			uid: account.uid,
			peerIdentifier: peerIdentifier
		)
	}

	public func deleteAllContactsForAccount() async throws {
		let account = try requireSignedInAccount()
		cancelRemoteListener()
		try await trustedContactsStore.deleteAllTrustedContacts(uid: account.uid)
		await revokeLocalSavedPeers()
	}

	public func revokeLocalSavedPeers() async {
		cancelRemoteListener()
		await clearLocalSavedPeers()
	}

	private func clearLocalSavedPeers() async {
		let currentPeers = (try? await peerDirectoryPort.listPeers()) ?? []
		var didChange = false
		for peer in currentPeers where peer.isSaved || peer.isTrusted {
			let removed = (try? await peerDirectoryPort.removePeer(id: peer.id)) ?? false
			if removed || peer.isTrusted {
				didChange = true
			}
		}

		if didChange {
			await onContactsReconciled()
		}
	}

	private func handleSessionState(_ session: AuthSessionState) async {
		switch session {
		case .signedIn(let account):
			await attachRemoteListener(forUid: account.uid)
		case .signedOut:
			await detachRemoteListenerAndRevokeLocal()
		}
	}

	private func attachRemoteListener(forUid uid: String) async {
		if activeSyncedUid == uid && remoteContactsTask != nil {
			return
		}

		cancelRemoteListener()
		activeSyncedUid = uid
		await clearLocalSavedPeers()
		guard activeSyncedUid == uid else { return }

		remoteContactsTask = Task { [weak self, trustedContactsStore] in
			for await remoteContacts in trustedContactsStore.observeTrustedContacts(uid: uid) {
				guard !Task.isCancelled else { break }
				await self?.reconcileRemoteContacts(remoteContacts, forUid: uid)
			}
		}
	}

	private func detachRemoteListenerAndRevokeLocal() async {
		cancelRemoteListener()
		await revokeLocalSavedPeers()
	}

	private func cancelRemoteListener() {
		remoteContactsTask?.cancel()
		remoteContactsTask = nil
		activeSyncedUid = nil
	}

	private func reconcileRemoteContacts(
		_ remoteContacts: [TrustedContactRecord],
		forUid uid: String
	) async {
		guard activeSyncedUid == uid else { return }
		let localPeers = (try? await peerDirectoryPort.listPeers()) ?? []
		let localById = Dictionary(
			localPeers.map { ($0.id, $0) },
			uniquingKeysWith: { _, latest in latest }
		)
		let remoteById = normalizedRemoteContactsById(
			remoteContacts,
			excludingLocalId: identityPort.currentIdentity().userNameId
		)

		let didUpsert = await upsertMissingOrChangedPeers(remoteById: remoteById, localById: localById)
		let didRemove = await removeStaleLocalPeers(localPeers: localPeers, remoteById: remoteById)
		if didUpsert || didRemove {
			await onContactsReconciled()
		}
	}

	private func upsertMissingOrChangedPeers(
		remoteById: [String: TrustedContactRecord],
		localById: [String: PeerBridgeModel]
	) async -> Bool {
		var didChange = false
		for remote in remoteById.values {
			let existing = localById[remote.peerIdentifier]
			let expectedFingerprint = resolvedFingerprintHex(existing: existing, remote: remote)
			if let existing, existing.isSaved,
				peerMatchesRemoteContact(existing, remote: remote, expectedFingerprint: expectedFingerprint)
			{
				continue
			}

			try? await peerDirectoryPort.addPeer(
				Peer(
					id: remote.peerIdentifier,
					displayAlias: remote.displayAlias,
					fingerprintHex: expectedFingerprint,
					isTrusted: remote.isTrusted,
					avatarEmoji: remote.avatarEmoji,
					deviceName: remote.deviceName
				)
			)
			didChange = true
		}

		return didChange
	}

	private func removeStaleLocalPeers(
		localPeers: [PeerBridgeModel],
		remoteById: [String: TrustedContactRecord]
	) async -> Bool {
		var didChange = false
		for peer in localPeers where (peer.isSaved || peer.isTrusted) && remoteById[peer.id] == nil {
			let removed = (try? await peerDirectoryPort.removePeer(id: peer.id)) ?? false
			if removed || peer.isTrusted {
				didChange = true
			}
		}

		return didChange
	}

	private func requireSignedInAccount() throws -> AuthenticatedAccount {
		guard case .signedIn(let account) = authSessionProvider.currentSession() else {
			throw TrustedContactsError.authenticationRequired
		}

		return account
	}

	private func isPlaceholderFingerprint(_ hex: String) -> Bool {
		let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmed.isEmpty || trimmed == placeholderFingerprintHex
	}

	private func resolvedFingerprintHex(
		existing: PeerBridgeModel?,
		remote: TrustedContactRecord
	) -> String {
		let trimmedRemote = remote.fingerprintHex.trimmingCharacters(in: .whitespacesAndNewlines)
		if !isPlaceholderFingerprint(trimmedRemote) {
			return trimmedRemote
		}

		if let existing {
			let trimmedExisting = existing.fingerprintHex.trimmingCharacters(in: .whitespacesAndNewlines)
			if trimmedExisting.count == 64 && !isPlaceholderFingerprint(trimmedExisting) {
				return trimmedExisting
			}
		}

		return placeholderFingerprintHex
	}

	private func peerMatchesRemoteContact(
		_ localPeer: PeerBridgeModel,
		remote: TrustedContactRecord,
		expectedFingerprint: String
	) -> Bool {
		localPeer.displayAlias == remote.displayAlias
			&& localPeer.deviceName == remote.deviceName
			&& localPeer.avatarEmoji == remote.avatarEmoji
			&& localPeer.fingerprintHex.caseInsensitiveCompare(expectedFingerprint) == .orderedSame
			&& localPeer.isTrusted == remote.isTrusted
	}

	private func normalizedRemoteContactsById(
		_ remoteContacts: [TrustedContactRecord],
		excludingLocalId localDeviceId: String
	) -> [String: TrustedContactRecord] {
		var result: [String: TrustedContactRecord] = [:]
		for contact in remoteContacts {
			let normalized = contact.normalized()
			guard !normalized.peerIdentifier.isEmpty else { continue }
			if !localDeviceId.isEmpty,
				normalized.peerIdentifier.caseInsensitiveCompare(localDeviceId) == .orderedSame
			{
				continue
			}

			result[normalized.peerIdentifier] = normalized
		}

		return result
	}
}
