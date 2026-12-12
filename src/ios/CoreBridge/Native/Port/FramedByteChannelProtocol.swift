import AirShipDomain
import Combine
import Foundation

public protocol FramedByteChannel: Sendable {
	func readFrame() async throws -> WireFrame
	func writeFrame(_ frame: WireFrame) async throws
	func close() async
}
