public struct WireManifestItem: Codable, Equatable, Sendable {
	public let id: String
	public let name: String
	public let byteSize: Int64
	public let mimeType: String
	public let isTextSnippet: Bool
	public let sha256Hex: String

	public init(
		id: String,
		name: String,
		byteSize: Int64,
		mimeType: String,
		isTextSnippet: Bool,
		sha256Hex: String
	) {
		self.id = id
		self.name = name
		self.byteSize = byteSize
		self.mimeType = mimeType
		self.isTextSnippet = isTextSnippet
		self.sha256Hex = sha256Hex
	}
}
