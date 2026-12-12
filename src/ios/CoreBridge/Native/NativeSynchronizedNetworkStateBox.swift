import AirShipDomain
import Foundation

internal final class NativeSynchronizedNetworkStateBox: @unchecked Sendable {
	private let lock = NSLock()
	private var storedState: NetworkInterfaceState

	init(initialValue: NetworkInterfaceState) {
		self.storedState = initialValue
	}

	func currentState() -> NetworkInterfaceState {
		return lock.withLock { storedState }
	}

	func update(_ updatedState: NetworkInterfaceState) {
		lock.withLock { storedState = updatedState }
	}
}
