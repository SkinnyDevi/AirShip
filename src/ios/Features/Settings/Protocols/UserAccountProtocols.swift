import Foundation

public protocol UserAccountReading: Sendable {
	func fetchCurrentProfile() async throws -> UserAccountProfile
}

public protocol UserAccountWriting: Sendable {
	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile
	func updateEmail(_ updatedEmail: String) async throws -> UserAccountProfile
	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile
	func deleteAccount() async throws
}

public typealias UserAccountStoring = UserAccountReading & UserAccountWriting

public protocol LocalIdentitySynchronizing: Sendable {
	func currentDeviceAlias() -> String
	func currentAvatarEmoji() -> String
	func syncDeviceAlias(_ updatedAlias: String) async throws
	func syncAvatarEmoji(_ updatedEmoji: String) async throws
	func resetDeviceIdentity() async throws
}

public protocol CloudTrustRevoking: Sendable {
	func revokeCloudTrustSession() async throws
}
