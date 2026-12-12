import Foundation

public protocol PackageSenderPort: Sendable {
	func sendPackage(
		to peerIdentifier: String,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws
	func cancelOutgoingTransfer() async
}
