import Combine
import Foundation

public enum TransferProgressPhase: Equatable, Sendable {
	case connecting
	case awaitingApproval
	case transferring(completedBytes: Int64, totalBytes: Int64)
	case completed
	case failed(String)
}

public struct TransferProgressUpdate: Equatable, Sendable {
	public let phase: TransferProgressPhase

	public init(phase: TransferProgressPhase) {
		self.phase = phase
	}
}
