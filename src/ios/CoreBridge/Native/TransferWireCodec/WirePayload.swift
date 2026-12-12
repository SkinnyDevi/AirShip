public struct WireStatusPayload: Codable, Equatable, Sendable {
	public let status: Int

	public init(status: Int) {
		self.status = status
	}
}

public struct WireItemRequestPayload: Codable, Equatable, Sendable {
	public let itemIds: [String]

	public init(itemIds: [String]) {
		self.itemIds = itemIds
	}
}

public struct WireItemHeaderPayload: Codable, Equatable, Sendable {
	public let itemId: String
	public let byteSize: Int64
	public let sha256Hex: String

	public init(itemId: String, byteSize: Int64, sha256Hex: String) {
		self.itemId = itemId
		self.byteSize = byteSize
		self.sha256Hex = sha256Hex
	}
}

public struct WireItemCompletePayload: Codable, Equatable, Sendable {
	public let itemId: String

	public init(itemId: String) {
		self.itemId = itemId
	}
}

public struct WireReasonPayload: Codable, Equatable, Sendable {
	public let reason: String

	public init(reason: String) {
		self.reason = reason
	}
}

public struct WireErrorPayload: Codable, Equatable, Sendable {
	public let message: String

	public init(message: String) {
		self.message = message
	}
}
