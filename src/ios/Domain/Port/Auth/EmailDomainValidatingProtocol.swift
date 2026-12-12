import Foundation

public protocol EmailDomainValidating: Sendable {
	func ensureDomainCanReceiveEmail(for normalizedEmail: String) async throws
}
