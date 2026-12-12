import Foundation

public struct ReceivedPackageItem: Identifiable, Equatable, Sendable {
	public let id: String
	public let name: String
	public let byteSize: Int64
	public let mimeType: String
	public let isTextSnippet: Bool
	public var textContent: String?
	public var localFileURL: URL?
	public var isDownloaded: Bool

	public init(
		id: String,
		name: String,
		byteSize: Int64,
		mimeType: String = "application/octet-stream",
		isTextSnippet: Bool = false,
		textContent: String? = nil,
		localFileURL: URL? = nil,
		isDownloaded: Bool = false
	) {
		self.id = id
		self.name = name
		self.byteSize = byteSize
		self.mimeType = mimeType
		self.isTextSnippet = isTextSnippet
		self.textContent = textContent
		self.localFileURL = localFileURL
		self.isDownloaded = isDownloaded
	}
}
