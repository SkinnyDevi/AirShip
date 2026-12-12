import Foundation

public struct AllowAllEmailDomainValidator: EmailDomainValidating {
	public init() {}

	public func ensureDomainCanReceiveEmail(for normalizedEmail: String) async throws {}
}
