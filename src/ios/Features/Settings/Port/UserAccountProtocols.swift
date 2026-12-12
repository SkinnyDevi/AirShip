import AirShipDomain
import Foundation

public protocol LocalIdentitySynchronizing: Sendable {
	func currentDeviceAlias() -> String
	func currentAvatarEmoji() -> String
	func currentDeviceName() -> String
	func syncDeviceAlias(_ updatedAlias: String) async throws
	func syncAvatarEmoji(_ updatedEmoji: String) async throws
	func syncDeviceName(_ updatedDeviceName: String) async throws
	func resetDeviceIdentity() async throws
}

public protocol CloudTrustRevoking: Sendable {
	func revokeCloudTrustSession() async throws
}
