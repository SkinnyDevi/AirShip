import Foundation

public protocol LocalIdentityPort: Sendable {
	var identityStream: AsyncStream<LocalDeviceIdentity> { get }

	func currentIdentity() -> LocalDeviceIdentity
	func updateAlias(_ updatedAlias: String) async throws
	func updateAvatarEmoji(_ updatedEmoji: String) async throws
	func updateDeviceName(_ updatedDeviceName: String) async throws
	func resetIdentity() async throws
}
