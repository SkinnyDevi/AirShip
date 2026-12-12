import Combine
import Foundation

public struct ManifestItemBridgeModel: Identifiable, Equatable, Sendable {
	public let id: String
	public let itemName: String
	public let byteSize: Int64
	public let mimeType: String

	public init(id: String, itemName: String, byteSize: Int64, mimeType: String) {
		self.id = id
		self.itemName = itemName
		self.byteSize = byteSize
		self.mimeType = mimeType
	}
}
