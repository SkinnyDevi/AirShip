import Foundation

public enum TransferProtocolConstants {
	public static let bonjourServiceType = "_airship._tcp"
	public static let protocolVersion = "1"
	public static let headerByteLength = 5
	public static let maxFramePayloadBytes: UInt32 = 1_048_576
	public static let chunkByteSize = 65_536
	public static let receivedDirectoryName = "Received"

	public static let txtPeerIdKey = "id"
	public static let txtAliasKey = "alias"
	public static let txtAvatarEmojiKey = "emoji"
	public static let txtDeviceNameKey = "dev"
	public static let txtFingerprintKey = "fp"
	public static let txtVersionKey = "ver"
	public static let defaultAvatarEmoji = "😊"
	public static let maxTxtDeviceNameUtf8Bytes = 64
}

public enum TransferCancellationConstants {
	public static let wireCancelledBySenderMessage = "Transfer cancelled by sender"
	public static var receiverCancelledBySenderAlert: String {
		AirShipLocalization.string("The transfer was cancelled by the sender.")
	}
}

public func defaultReceivedDownloadsDirectoryURL() -> URL {
	let fileManager = FileManager.default
	let baseDirectory =
		fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
		?? fileManager.temporaryDirectory
	return baseDirectory.appendingPathComponent(
		TransferProtocolConstants.receivedDirectoryName,
		isDirectory: true
	)
}
