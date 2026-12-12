import Foundation

public protocol UserAccountReading: Sendable {
	func fetchCurrentProfile() async throws -> UserAccountProfile
}
