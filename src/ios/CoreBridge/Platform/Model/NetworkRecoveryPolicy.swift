import Foundation

public struct NetworkRecoveryPolicy: Equatable, Sendable {
	public let initialDelayNanoseconds: UInt64
	public let maximumDelayNanoseconds: UInt64
	public let maxConsecutiveAttempts: Int

	public static let standard = NetworkRecoveryPolicy(
		initialDelayNanoseconds: 500_000_000,
		maximumDelayNanoseconds: 15_000_000_000,
		maxConsecutiveAttempts: 5
	)

	public init(
		initialDelayNanoseconds: UInt64,
		maximumDelayNanoseconds: UInt64,
		maxConsecutiveAttempts: Int
	) {
		self.initialDelayNanoseconds = initialDelayNanoseconds
		self.maximumDelayNanoseconds = maximumDelayNanoseconds
		self.maxConsecutiveAttempts = maxConsecutiveAttempts
	}
}
