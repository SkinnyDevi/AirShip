import Foundation

public protocol CloudTrustRevoking: Sendable {
	func revokeCloudTrustSession() async throws
}
