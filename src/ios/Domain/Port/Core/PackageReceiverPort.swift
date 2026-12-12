import Foundation

public protocol PackageReceiverPort: Sendable {
	var incomingPackageEvents: AsyncStream<IncomingPackageEvent> { get }

	func downloadItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws -> [DownloadedItemResult]
	func finishPackage(packageId: String) async
	func rejectPackage(packageId: String, reason: String) async
}
