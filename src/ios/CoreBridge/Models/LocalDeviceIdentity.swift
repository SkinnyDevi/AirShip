import Foundation

public struct LocalDeviceIdentity: Equatable, Sendable {
	public let userNameId: String
	public let displayAlias: String
	public let fingerprintHex: String
	public let publicKeyBytes: Data

	public init(
		userNameId: String,
		displayAlias: String,
		fingerprintHex: String,
		publicKeyBytes: Data
	) {
		self.userNameId = userNameId
		self.displayAlias = displayAlias
		self.fingerprintHex = fingerprintHex
		self.publicKeyBytes = publicKeyBytes
	}
}
