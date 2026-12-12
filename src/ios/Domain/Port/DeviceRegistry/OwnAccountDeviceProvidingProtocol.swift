import Foundation

public protocol OwnAccountDeviceProviding: Sendable {
	func currentOwnDeviceIds() -> Set<String>
	func observeOwnDeviceIds() -> AsyncStream<Set<String>>
}
