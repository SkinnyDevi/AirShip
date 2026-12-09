import Foundation

public enum UserAccountStorageKeys {
	public static let defaultSuiteName = "com.skdvcsm.airship.userAccount"
	internal static let username = "airship.userAccount.username"
	internal static let avatarEmoji = "airship.userAccount.avatarEmoji"
}

public final class LocalUserAccountStore: UserAccountStoring, @unchecked Sendable {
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
	private let coreBridge: any AirShipCoreBridgeProtocol

	public init(coreBridge: any AirShipCoreBridgeProtocol) {
		self.coreBridge = coreBridge
	}

	public func currentDeviceAlias() -> String {
		coreBridge.getLocalDisplayAlias()
	}

	public func currentAvatarEmoji() -> String {
		coreBridge.getLocalAvatarEmoji()
	}

	public func currentDeviceName() -> String {
		coreBridge.getLocalDeviceName()
	}

	public func syncDeviceAlias(_ updatedAlias: String) async throws {
		try await coreBridge.updateLocalAlias(updatedAlias)
	}

	public func syncAvatarEmoji(_ updatedEmoji: String) async throws {
		try await coreBridge.updateLocalAvatarEmoji(updatedEmoji)
	}

	public func syncDeviceName(_ updatedDeviceName: String) async throws {
		try await coreBridge.updateLocalDeviceName(updatedDeviceName)
	}

	public func resetDeviceIdentity() async throws {
		try await coreBridge.resetLocalIdentity()
	}
}
