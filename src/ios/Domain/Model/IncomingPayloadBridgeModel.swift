import Combine
import Foundation

public struct IncomingPackageItemBridgeModel: Identifiable, Equatable, Sendable {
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

public struct IncomingPackageOffer: Identifiable, Equatable, Sendable {
	public let id: String
	public let senderIdentifier: String
	public let senderAlias: String
	public let senderFingerprintHex: String
	public let items: [IncomingPackageItemBridgeModel]

	public init(
		id: String,
		senderIdentifier: String,
		senderAlias: String,
		senderFingerprintHex: String,
		items: [IncomingPackageItemBridgeModel]
	) {
		self.id = id
		self.senderIdentifier = senderIdentifier
		self.senderAlias = senderAlias
		self.senderFingerprintHex = senderFingerprintHex
		self.items = items
	}
}

public enum IncomingPackageEvent: Equatable, Sendable {
	case offerReceived(IncomingPackageOffer)
	case cancelledBySender(packageId: String, senderAlias: String)
}

public struct DownloadedItemResult: Equatable, Sendable {
	public let itemId: String
	public let savedFileURL: URL?
	public let textContent: String?

	public init(itemId: String, savedFileURL: URL?, textContent: String?) {
		self.itemId = itemId
		self.savedFileURL = savedFileURL
		self.textContent = textContent
	}
}
