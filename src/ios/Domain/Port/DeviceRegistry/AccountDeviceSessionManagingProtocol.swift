import Foundation

public protocol AccountDeviceSessionManaging: Sendable {
	func syncCurrentDeviceIfSignedIn() async
	func unregisterCurrentDeviceAndClear() async
	func deleteAllAccountDevicesAndClear() async throws
}
