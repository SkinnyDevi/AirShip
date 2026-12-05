import Foundation

// -----------------------------------------------------------------------------
// 1. Account Storage Protocols (ISP + Firebase-Ready Async Boundary)
// -----------------------------------------------------------------------------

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

// -----------------------------------------------------------------------------
// 2. Local Device Identity Synchronization Protocol
// -----------------------------------------------------------------------------

public protocol LocalIdentitySynchronizing: Sendable {
	func currentDeviceAlias() -> String
	func syncDeviceAlias(_ updatedAlias: String) async throws
	func resetDeviceIdentity() async throws
}
