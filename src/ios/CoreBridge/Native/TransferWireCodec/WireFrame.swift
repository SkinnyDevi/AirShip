import AirShipCoreBridge
import AirShipDomain
import Foundation

public struct WireFrame: Equatable, Sendable {
	public let frameType: WireFrameType
	public let payloadBytes: Data

	public init(frameType: WireFrameType, payloadBytes: Data = Data()) throws {
		guard payloadBytes.count <= Int(TransferProtocolConstants.maxFramePayloadBytes) else {
			throw CoreBridgeError.invalidPayload(
				"Frame payload exceeds \(TransferProtocolConstants.maxFramePayloadBytes) bytes"
			)
		}
		self.frameType = frameType
		self.payloadBytes = payloadBytes
	}

	public func encodeHeaderAndPayload() throws -> Data {
		let payloadCount = payloadBytes.count
		guard payloadCount <= Int(TransferProtocolConstants.maxFramePayloadBytes) else {
			throw CoreBridgeError.invalidPayload("Frame payload exceeds maximum size")
		}
		var packet = Data(capacity: TransferProtocolConstants.headerByteLength + payloadCount)
		packet.append(frameType.rawValue)
		var bigEndianLength = UInt32(payloadCount).bigEndian
		withUnsafeBytes(of: &bigEndianLength) { lengthBytes in
			packet.append(contentsOf: lengthBytes)
		}
		packet.append(payloadBytes)
		return packet
	}

	public static func decodeHeader(_ headerBytes: Data) throws -> (WireFrameType, UInt32) {
		guard headerBytes.count == TransferProtocolConstants.headerByteLength else {
			throw CoreBridgeError.invalidPayload("Expected 5-byte frame header")
		}
		let rawTypeByte = headerBytes[headerBytes.startIndex]
		guard let frameType = WireFrameType(rawValue: rawTypeByte) else {
			throw CoreBridgeError.invalidPayload("Unknown wire frame type: \(rawTypeByte)")
		}
		let lengthSlice = headerBytes.dropFirst()
		let payloadLength = lengthSlice.reduce(UInt32(0)) { accumulated, nextByte in
			(accumulated << 8) | UInt32(nextByte)
		}
		guard payloadLength <= TransferProtocolConstants.maxFramePayloadBytes else {
			throw CoreBridgeError.invalidPayload("Incoming frame size \(payloadLength) exceeds limit")
		}
		return (frameType, payloadLength)
	}
}
