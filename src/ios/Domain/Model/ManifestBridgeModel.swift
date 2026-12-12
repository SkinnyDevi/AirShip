import Combine
import Foundation

public struct ManifestBridgeModel: Identifiable, Equatable, Sendable {
	public let id: String
	public let senderIdentifier: String
	public let items: [ManifestItemBridgeModel]
	public let totalByteSize: Int64

	public init(id: String, senderIdentifier: String, items: [ManifestItemBridgeModel]) {
		self.id = id
		self.senderIdentifier = senderIdentifier
		self.items = items
		self.totalByteSize = items.reduce(0) { accumulated, nextItem in
			accumulated + nextItem.byteSize
		}
	}
}
