import Foundation

public struct LiveRecoveryDelayScheduler: RecoveryDelayScheduling {
	public init() {}

	public func sleep(nanoseconds: UInt64) async throws {
		try await Task.sleep(nanoseconds: nanoseconds)
	}
}
