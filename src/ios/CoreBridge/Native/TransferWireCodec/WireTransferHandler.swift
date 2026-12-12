import AirShipDomain
import CryptoKit
import Foundation

public final class WireTransferHandler {

	public static func computeBytesSha256Hex(_ rawBytes: Data) -> String {
		let digest = SHA256.hash(data: rawBytes)
		return digest.map { String(format: "%02x", $0) }.joined()
	}

	public static func computeFileSha256Hex(at fileURL: URL) throws -> String {
		let fileHandle = try FileHandle(forReadingFrom: fileURL)
		defer { try? fileHandle.close() }

		var hasher = SHA256()
		while true {
			let chunk = try fileHandle.read(upToCount: TransferProtocolConstants.chunkByteSize)
			guard let chunk, !chunk.isEmpty else { break }
			hasher.update(data: chunk)
		}
		let digest = hasher.finalize()
		return digest.map { String(format: "%02x", $0) }.joined()
	}

	public static func sanitizedDownloadFilename(_ candidateName: String) -> String {
		let lastComponent = (candidateName as NSString).lastPathComponent
		let cleaned =
			lastComponent
			.replacingOccurrences(of: "/", with: "_")
			.replacingOccurrences(of: "\0", with: "")
			.trimmingCharacters(in: .whitespacesAndNewlines)

		if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
			return "AirShip_Item_\(UUID().uuidString.prefix(8))"
		}
		return cleaned
	}

	public static func uniqueDestinationFileURL(in directoryURL: URL, preferredFilename: String)
		-> URL
	{
		let safeName = sanitizedDownloadFilename(preferredFilename)
		let fileManager = FileManager.default
		let initialURL = directoryURL.appendingPathComponent(safeName)
		guard fileManager.fileExists(atPath: initialURL.path) else {
			return initialURL
		}

		let nsName = safeName as NSString
		let stem = nsName.deletingPathExtension
		let ext = nsName.pathExtension
		var attempt = 1
		while true {
			let suffixedName = ext.isEmpty ? "\(stem) (\(attempt))" : "\(stem) (\(attempt)).\(ext)"
			let candidateURL = directoryURL.appendingPathComponent(suffixedName)
			if !fileManager.fileExists(atPath: candidateURL.path) {
				return candidateURL
			}
			attempt += 1
		}
	}

	public static func encodeWireFrame<Payload: Encodable>(
		type frameType: WireFrameType,
		payload: Payload
	) throws -> WireFrame {
		let encodedBytes = try JSONEncoder().encode(payload)
		return try WireFrame(frameType: frameType, payloadBytes: encodedBytes)
	}

	public static func decodeWirePayload<Payload: Decodable>(
		_ payloadType: Payload.Type,
		from frame: WireFrame
	) throws -> Payload {
		return try JSONDecoder().decode(payloadType, from: frame.payloadBytes)
	}
}
