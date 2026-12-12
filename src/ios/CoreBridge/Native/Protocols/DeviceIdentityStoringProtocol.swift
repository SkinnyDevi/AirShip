import AirShipDomain
import Foundation

public protocol DeviceIdentityStoring: Sendable {
	func loadOrCreateIdentity() -> LocalDeviceIdentity
	func updateDisplayAlias(_ alias: String) -> LocalDeviceIdentity
	func updateAvatarEmoji(_ emoji: String) -> LocalDeviceIdentity
	func regenerateIdentity() -> LocalDeviceIdentity
}
