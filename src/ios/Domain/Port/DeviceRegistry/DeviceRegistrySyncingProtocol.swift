import Foundation

public protocol DeviceRegistrySyncing: Sendable {
	func registerOrUpdateCurrentDevice(_ record: RegisteredDeviceRecord) async throws
	func fetchAccountDevices() async throws -> [RegisteredDeviceRecord]
	func removeDevice(userNameId: String) async throws
	func deleteAllAccountDevices() async throws
}
