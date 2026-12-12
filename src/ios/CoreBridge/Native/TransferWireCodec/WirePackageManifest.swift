public struct WirePackageManifest: Codable, Equatable, Sendable {
	public let packageId: String
	public let senderId: String
	public let senderAlias: String
	public let senderFingerprint: String
	public let items: [WireManifestItem]

	public init(
		packageId: String,
		senderId: String,
		senderAlias: String,
		senderFingerprint: String,
		items: [WireManifestItem]
	) {
		self.packageId = packageId
		self.senderId = senderId
		self.senderAlias = senderAlias
		self.senderFingerprint = senderFingerprint
		self.items = items
	}
}
