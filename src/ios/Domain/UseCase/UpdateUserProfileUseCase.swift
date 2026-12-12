import Foundation

public struct UpdateUserProfileUseCase: Sendable {
	private let accountStore: any UserAccountStoring
	private let identityPort: any LocalIdentityPort
	private let deviceSessionManager: (any AccountDeviceSessionManaging)?

	public init(
		accountStore: any UserAccountStoring,
		identityPort: any LocalIdentityPort,
		deviceSessionManager: (any AccountDeviceSessionManaging)? = nil
	) {
		self.accountStore = accountStore
		self.identityPort = identityPort
		self.deviceSessionManager = deviceSessionManager
	}

	public func loadAndSyncProfile() async throws -> UserAccountProfile {
		let loadedProfile = try await accountStore.fetchCurrentProfile()
		if loadedProfile.avatarEmoji != identityPort.currentIdentity().avatarEmoji {
			try? await identityPort.updateAvatarEmoji(loadedProfile.avatarEmoji)
		}

		return loadedProfile
	}

	public func updateUsername(_ rawUsername: String) async throws -> UserAccountProfile {
		let validatedUsername = try validateAccountUsername(rawUsername).get()
		let updatedProfile = try await accountStore.updateUsername(validatedUsername)
		try await identityPort.updateAlias(updatedProfile.username)
		await deviceSessionManager?.syncCurrentDeviceIfSignedIn()
		return updatedProfile
	}

	public func updateAvatarEmoji(_ rawEmoji: String) async throws -> UserAccountProfile {
		let validatedEmoji = try validateAvatarEmoji(rawEmoji).get()
		let updatedProfile = try await accountStore.updateAvatarEmoji(validatedEmoji)
		try await identityPort.updateAvatarEmoji(updatedProfile.avatarEmoji)
		await deviceSessionManager?.syncCurrentDeviceIfSignedIn()
		return updatedProfile
	}

	public func updateDeviceName(_ rawDeviceName: String) async throws -> String {
		let validatedName = try validateDeviceName(rawDeviceName).get()
		try await identityPort.updateDeviceName(validatedName)
		await deviceSessionManager?.syncCurrentDeviceIfSignedIn()
		return identityPort.currentIdentity().deviceName
	}
}
