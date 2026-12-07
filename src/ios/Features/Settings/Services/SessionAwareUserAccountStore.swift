import Foundation

public final class SessionAwareUserAccountStore: UserAccountStoring, Sendable {
	private let localStore: any UserAccountStoring
	private let cloudStore: any UserAccountStoring
	private let authSessionProvider: any AuthSessionProviding

	public init(
		localStore: any UserAccountStoring,
		cloudStore: any UserAccountStoring,
		authSessionProvider: any AuthSessionProviding
	) {
		self.localStore = localStore
		self.cloudStore = cloudStore
		self.authSessionProvider = authSessionProvider
	}

	public func fetchCurrentProfile() async throws -> UserAccountProfile {
		try await activeStore().fetchCurrentProfile()
	}

	public func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		guard authSessionProvider.currentSession().isAuthenticated else {
			return try await localStore.updateUsername(updatedUsername)
		}

		let updated = try await cloudStore.updateUsername(updatedUsername)
		_ = try? await localStore.updateUsername(updated.username)

		return updated
	}

	public func updateEmail(_ updatedEmail: String) async throws -> UserAccountProfile {
		try await activeStore().updateEmail(updatedEmail)
	}

	public func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		guard authSessionProvider.currentSession().isAuthenticated else {
			return try await localStore.updateAvatarEmoji(updatedEmoji)
		}

		let updated = try await cloudStore.updateAvatarEmoji(updatedEmoji)
		_ = try? await localStore.updateAvatarEmoji(updated.avatarEmoji)

		return updated
	}

	public func deleteAccount() async throws {
		guard authSessionProvider.currentSession().isAuthenticated else {
			try await localStore.deleteAccount()
			return
		}

		try await cloudStore.deleteAccount()
		try await localStore.deleteAccount()
	}

	private func activeStore() -> any UserAccountStoring {
		authSessionProvider.currentSession().isAuthenticated ? cloudStore : localStore
	}
}
