import AirShipDomain
import Foundation

public enum UserAccountStorageKeys {
	public static let defaultSuiteName = "com.skdvcsm.airship.userAccount"
	internal static let username = "airship.userAccount.username"
	internal static let avatarEmoji = "airship.userAccount.avatarEmoji"
}

public typealias LocalUserProfileStore = LocalUserAccountStore

public final class LocalUserAccountStore: UserProfilePort, @unchecked Sendable {
	private let lock = NSLock()
	private let defaultsSuiteName: String
	private let defaultUsernameProvider: @Sendable () -> String

	public init(
		suiteName: String = UserAccountStorageKeys.defaultSuiteName,
		defaultUsernameProvider: @escaping @Sendable () -> String
	) {
		self.defaultsSuiteName = suiteName
		self.defaultUsernameProvider = defaultUsernameProvider
	}

	public func fetchCurrentProfile() async throws -> UserAccountProfile {
		lock.withLock {
			loadProfileLocked()
		}
	}

	public func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		let validatedUsername = try validateAccountUsername(updatedUsername).get()
		return lock.withLock {
			let defaults = resolvedUserDefaults()
			defaults.set(validatedUsername, forKey: UserAccountStorageKeys.username)
			return loadProfileLocked()
		}
	}

	public func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		let validatedEmoji = try validateAvatarEmoji(updatedEmoji).get()
		return lock.withLock {
			let defaults = resolvedUserDefaults()
			defaults.set(validatedEmoji, forKey: UserAccountStorageKeys.avatarEmoji)
			return loadProfileLocked()
		}
	}

	public func deleteAccount() async throws {
		lock.withLock {
			let defaults = resolvedUserDefaults()
			defaults.removeObject(forKey: UserAccountStorageKeys.username)
			defaults.removeObject(forKey: UserAccountStorageKeys.avatarEmoji)
		}
	}

	private func resolvedUserDefaults() -> UserDefaults {
		UserDefaults(suiteName: defaultsSuiteName) ?? .standard
	}

	private func loadProfileLocked() -> UserAccountProfile {
		let defaults = resolvedUserDefaults()
		let storedUsername = defaults.string(forKey: UserAccountStorageKeys.username)
		let storedEmoji = defaults.string(forKey: UserAccountStorageKeys.avatarEmoji)

		let resolvedUsername = resolvedNonEmptyValue(storedUsername) ?? defaultUsernameProvider()
		let resolvedEmoji = resolvedNonEmptyValue(storedEmoji) ?? UserAccountDefaults.defaultAvatarEmoji
		return UserAccountProfile(
			username: resolvedUsername,
			email: "",
			avatarEmoji: resolvedEmoji
		)
	}

	private func resolvedNonEmptyValue(_ rawValue: String?) -> String? {
		guard let rawValue else { return nil }
		let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmed.isEmpty ? nil : trimmed
	}
}

public final class CoreBridgeIdentitySynchronizer: LocalIdentitySynchronizing {
	private let identityPort: any LocalIdentityPort

	public init(identityPort: any LocalIdentityPort) {
		self.identityPort = identityPort
	}

	public func currentDeviceAlias() -> String {
		identityPort.currentIdentity().displayAlias
	}

	public func currentAvatarEmoji() -> String {
		identityPort.currentIdentity().avatarEmoji
	}

	public func currentDeviceName() -> String {
		identityPort.currentIdentity().deviceName
	}

	public func syncDeviceAlias(_ updatedAlias: String) async throws {
		try await identityPort.updateAlias(updatedAlias)
	}

	public func syncAvatarEmoji(_ updatedEmoji: String) async throws {
		try await identityPort.updateAvatarEmoji(updatedEmoji)
	}

	public func syncDeviceName(_ updatedDeviceName: String) async throws {
		try await identityPort.updateDeviceName(updatedDeviceName)
	}

	public func resetDeviceIdentity() async throws {
		try await identityPort.resetIdentity()
	}
}
