import Combine
import Foundation

public struct PeerBridgeModel: Identifiable, Equatable, Sendable {
	public let id: String
	public let displayAlias: String
	public let fingerprintHex: String
	public let isTrusted: Bool

	public init(id: String, displayAlias: String, fingerprintHex: String, isTrusted: Bool) {
		self.id = id
		self.displayAlias = displayAlias
		self.fingerprintHex = fingerprintHex
		self.isTrusted = isTrusted
	}
}
