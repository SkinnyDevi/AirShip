public struct ResolvedPeerAdditionResult: Equatable, Sendable {
	public let contactRecord: TrustedContactRecord
	public let wasDirectoryResolved: Bool

	public init(contactRecord: TrustedContactRecord, wasDirectoryResolved: Bool) {
		self.contactRecord = contactRecord
		self.wasDirectoryResolved = wasDirectoryResolved
	}
}
