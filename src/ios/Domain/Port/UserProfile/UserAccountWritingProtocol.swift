import Foundation

public protocol UserAccountWriting: Sendable {
	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile
	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile
	func deleteAccount() async throws
}
