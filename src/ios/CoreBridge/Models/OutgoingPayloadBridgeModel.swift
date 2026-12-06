import Combine
import Foundation

public enum OutgoingPayloadSource: Equatable, Sendable {
	case fileURL(URL)
	case textContent(String)
}

public struct OutgoingTransferItem: Identifiable, Equatable, Sendable {
	public let id: String
	public let name: String
	public let byteSize: Int64
	public let mimeType: String
	public let isTextSnippet: Bool
	public let payloadSource: OutgoingPayloadSource

	public init(
		id: String,
		name: String,
		byteSize: Int64,
		mimeType: String,
		isTextSnippet: Bool,
		payloadSource: OutgoingPayloadSource
	) {
		self.id = id
		self.name = name
		self.byteSize = byteSize
		self.mimeType = mimeType
		self.isTextSnippet = isTextSnippet
		self.payloadSource = payloadSource
	}
}
