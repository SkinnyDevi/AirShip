import Foundation

public final class InMemoryDeviceRegistry: DeviceRegistrySyncing, PeerDirectoryLookingUp,
	@unchecked Sendable
{
	private let lock = NSLock()
	private let authSessionProvider: any AuthSessionProviding
	private var devicesByUid: [String: [String: RegisteredDeviceRecord]] = [:]
	private var directoryById: [String: PeerDirectoryEntry] = [:]
	private var simulatedError: Error?

	public init(authSessionProvider: any AuthSessionProviding) {
		self.authSessionProvider = authSessionProvider
	}

	public func setSimulatedError(_ error: Error?) {
		lock.withLock { simulatedError = error }
	}

	public func registerOrUpdateCurrentDevice(_ record: RegisteredDeviceRecord) async throws {
		try throwIfSimulatedError()
		let account = try requireSignedInAccount()
		let directoryEntry = PeerDirectoryEntry(
			ownerUid: account.uid,
			userNameId: record.userNameId,
			displayAlias: record.displayAlias,
			deviceName: record.deviceName,
			avatarEmoji: record.avatarEmoji,
			fingerprintHex: record.fingerprintHex
		)
		lock.withLock {
			var accountDevices = devicesByUid[account.uid] ?? [:]
			accountDevices[record.userNameId] = record
			devicesByUid[account.uid] = accountDevices
			directoryById[record.userNameId] = directoryEntry
		}
	}

	public func fetchAccountDevices() async throws -> [RegisteredDeviceRecord] {
		try throwIfSimulatedError()
		let account = try requireSignedInAccount()
		return lock.withLock {
			let records = devicesByUid[account.uid]?.values.map { $0 } ?? []
			return records.sorted { $0.userNameId < $1.userNameId }
		}
	}

	public func removeDevice(userNameId: String) async throws {
		try throwIfSimulatedError()
		let account = try requireSignedInAccount()
		lock.withLock {
			devicesByUid[account.uid]?[userNameId] = nil
			if directoryById[userNameId]?.ownerUid == account.uid {
				directoryById[userNameId] = nil
			}
		}
	}

	public func deleteAllAccountDevices() async throws {
		try throwIfSimulatedError()
		let account = try requireSignedInAccount()
		lock.withLock {
			let removedIds = Array(devicesByUid[account.uid]?.keys ?? [:].keys)
			devicesByUid[account.uid] = nil
			for deviceId in removedIds where directoryById[deviceId]?.ownerUid == account.uid {
				directoryById[deviceId] = nil
			}
		}
	}

	public func lookupPeer(userNameId: String) async throws -> PeerDirectoryEntry? {
		try throwIfSimulatedError()
		_ = try requireSignedInAccount()
		let trimmedId = userNameId.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedId.isEmpty else { return nil }
		return lock.withLock {
			if let exactMatch = directoryById[trimmedId] {
				return exactMatch
			}
			return directoryById.values.first {
				$0.userNameId.caseInsensitiveCompare(trimmedId) == .orderedSame
			}
		}
	}

	private func requireSignedInAccount() throws -> AuthenticatedAccount {
		guard case .signedIn(let account) = authSessionProvider.currentSession() else {
			throw DeviceRegistryError.authenticationRequired
		}
		return account
	}

	private func throwIfSimulatedError() throws {
		let pendingError = lock.withLock { simulatedError }
		if let pendingError {
			throw pendingError
		}
	}
}
