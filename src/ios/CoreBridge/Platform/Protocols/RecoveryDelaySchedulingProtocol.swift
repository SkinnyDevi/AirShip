import Foundation

public protocol RecoveryDelayScheduling: Sendable {
	func sleep(nanoseconds: UInt64) async throws
}
