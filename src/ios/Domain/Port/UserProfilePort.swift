import Foundation

public protocol UserAccountReading: Sendable {
	func fetchCurrentProfile() async throws -> UserAccountProfile
}

public protocol UserAccountWriting: Sendable {
	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile
	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile
	func deleteAccount() async throws
}

public typealias UserAccountStoring = UserAccountReading & UserAccountWriting
public typealias UserProfilePort = UserAccountStoring
