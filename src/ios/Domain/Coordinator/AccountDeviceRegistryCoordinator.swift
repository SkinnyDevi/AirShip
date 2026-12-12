import Foundation

private func nonEmptyTrimmed(_ rawValue: String?) -> String? {
	guard let rawValue else { return nil }
	let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
	return trimmed.isEmpty ? nil : trimmed
}

public func annotatingOwnAccountDevices(
	_ peers: [PeerBridgeModel],
	ownDeviceIds: Set<String>
) -> [PeerBridgeModel] {
	return peers.map { peer in
		PeerBridgeModel(
			id: peer.id,
			displayAlias: peer.displayAlias,
			fingerprintHex: peer.fingerprintHex,
			isTrusted: peer.isTrusted,
			avatarEmoji: peer.avatarEmoji,
			deviceName: peer.deviceName,
			isOwnAccountDevice: ownDeviceIds.contains(peer.id),
			isSaved: peer.isSaved
		)
	}
}

public final class AccountDeviceRegistryCoordinator: OwnAccountDeviceProviding,
	AccountDeviceSessionManaging,
	@unchecked Sendable
{
	private let identityPort: any LocalIdentityPort
	private let authSessionProvider: any AuthSessionProviding
	private let authSessionValidator: (any AuthSessionValidating)?
	private let accountReader: (any UserAccountReading)?
	private let deviceRegistry: any DeviceRegistrySyncing
	private let platform: String

	private let lock = NSLock()
	private var ownDeviceIds: Set<String> = []
	private var continuations: [UUID: AsyncStream<Set<String>>.Continuation] = [:]

	public init(
		identityPort: any LocalIdentityPort,
		authSessionProvider: any AuthSessionProviding,
		authSessionValidator: (any AuthSessionValidating)? = nil,
		accountReader: (any UserAccountReading)? = nil,
		deviceRegistry: any DeviceRegistrySyncing,
		platform: String = "ios"
	) {
		self.identityPort = identityPort
		self.authSessionProvider = authSessionProvider
		self.authSessionValidator = authSessionValidator
		self.accountReader = accountReader
		self.deviceRegistry = deviceRegistry
		self.platform = platform
	}

	public func currentOwnDeviceIds() -> Set<String> {
		lock.withLock { ownDeviceIds }
	}

	public func observeOwnDeviceIds() -> AsyncStream<Set<String>> {
		let subscriptionId = UUID()
		let initialIds = currentOwnDeviceIds()
		return AsyncStream { continuation in
			registerObserver(id: subscriptionId, continuation: continuation)
			continuation.yield(initialIds)
			continuation.onTermination = { [weak self] _ in
				self?.removeObserver(id: subscriptionId)
			}
		}
	}

	public func startObservingAuthSession() async {
		await handleSessionState(authSessionProvider.currentSession())
		for await session in authSessionProvider.observeSession() {
			await handleSessionState(session)
		}
	}

	public func syncCurrentDeviceIfSignedIn() async {
		guard case .signedIn(let account) = authSessionProvider.currentSession() else {
			updateOwnDeviceIds([])
			return
		}
		await syncCurrentDevice(for: account)
	}

	public func unregisterCurrentDeviceAndClear() async {
		let localId = identityPort.currentIdentity().userNameId
		try? await deviceRegistry.removeDevice(userNameId: localId)
		updateOwnDeviceIds([])
	}

	public func deleteAllAccountDevicesAndClear() async throws {
		try await deviceRegistry.deleteAllAccountDevices()
		updateOwnDeviceIds([])
	}

	private func handleSessionState(_ session: AuthSessionState) async {
		switch session {
		case .signedOut:
			updateOwnDeviceIds([])
		case .signedIn(let account):
			await syncCurrentDevice(for: account)
		}
	}

	private func syncCurrentDevice(for account: AuthenticatedAccount) async {
		if let authSessionValidator {
			let validatedSession = await authSessionValidator.validateCurrentSession()
			guard case .signedIn(let activeAccount) = validatedSession,
				activeAccount.uid == account.uid
			else {
				updateOwnDeviceIds([])
				return
			}
		}

		let record = await buildCurrentDeviceRecord(for: account)
		do {
			try await deviceRegistry.registerOrUpdateCurrentDevice(record)
			let devices = try await deviceRegistry.fetchAccountDevices()
			guard case .signedIn(let activeAccount) = authSessionProvider.currentSession(),
				activeAccount.uid == account.uid
			else {
				return
			}
			updateOwnDeviceIds(Set(devices.map(\.userNameId)))
		} catch {
		}
	}

	private func buildCurrentDeviceRecord(for account: AuthenticatedAccount) async
		-> RegisteredDeviceRecord
	{
		let identity = identityPort.currentIdentity()
		let profile = try? await accountReader?.fetchCurrentProfile()
		let resolvedAlias =
			nonEmptyTrimmed(profile?.username)
			?? nonEmptyTrimmed(account.displayName)
			?? identity.displayAlias
		let resolvedAvatarEmoji = resolvedPeerAvatarEmoji(
			profile?.avatarEmoji ?? identity.avatarEmoji
		)
		return RegisteredDeviceRecord(
			userNameId: identity.userNameId,
			deviceName: identity.deviceName,
			displayAlias: resolvedAlias,
			avatarEmoji: resolvedAvatarEmoji,
			fingerprintHex: identity.fingerprintHex,
			publicKeyBase64: identity.publicKeyBytes.base64EncodedString(),
			platform: platform,
			ownerUid: account.uid
		)
	}

	private func updateOwnDeviceIds(_ updatedIds: Set<String>) {
		let observers = lock.withLock { () -> [AsyncStream<Set<String>>.Continuation] in
			ownDeviceIds = updatedIds
			return Array(continuations.values)
		}
		for continuation in observers {
			continuation.yield(updatedIds)
		}
	}

	private func registerObserver(
		id: UUID,
		continuation: AsyncStream<Set<String>>.Continuation
	) {
		lock.withLock { continuations[id] = continuation }
	}

	private func removeObserver(id: UUID) {
		_ = lock.withLock { continuations.removeValue(forKey: id) }
	}
}
