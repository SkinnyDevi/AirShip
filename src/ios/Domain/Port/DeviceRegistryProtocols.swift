import Foundation

public protocol DeviceRegistrySyncing: Sendable {
	func registerOrUpdateCurrentDevice(_ record: RegisteredDeviceRecord) async throws
	func fetchAccountDevices() async throws -> [RegisteredDeviceRecord]
	func removeDevice(userNameId: String) async throws
	func deleteAllAccountDevices() async throws
}

public protocol PeerDirectoryLookingUp: Sendable {
	func lookupPeer(userNameId: String) async throws -> PeerDirectoryEntry?
}

public protocol OwnAccountDeviceProviding: Sendable {
	func currentOwnDeviceIds() -> Set<String>
	func observeOwnDeviceIds() -> AsyncStream<Set<String>>
}

public protocol AccountDeviceSessionManaging: Sendable {
	func syncCurrentDeviceIfSignedIn() async
	func unregisterCurrentDeviceAndClear() async
	func deleteAllAccountDevicesAndClear() async throws
}
