import AirShipDomain
import Foundation
import UniformTypeIdentifiers

public struct StagedAttachmentInput: Equatable, Sendable {
	public let temporaryFileURL: URL
	public let sourceKind: AttachmentSourceKind
	public let fallbackContentType: UTType?
	public let cleanupParentDirectory: Bool

	public init(
		temporaryFileURL: URL,
		sourceKind: AttachmentSourceKind,
		fallbackContentType: UTType? = nil,
		cleanupParentDirectory: Bool = false
	) {
		self.temporaryFileURL = temporaryFileURL
		self.sourceKind = sourceKind
		self.fallbackContentType = fallbackContentType
		self.cleanupParentDirectory = cleanupParentDirectory
	}
}
