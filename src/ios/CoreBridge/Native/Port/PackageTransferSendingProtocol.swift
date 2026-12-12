import AirShipDomain
import Foundation

public protocol PackageTransferSending: Sendable {
	func sendPackage(
		channel: any FramedByteChannel,
		senderIdentity: LocalDeviceIdentity,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) async throws
}
