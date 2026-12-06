import Combine
import Foundation

public enum CoreBridgeError: Error, LocalizedError, Equatable {
	case initializationFailed(String)
	case peerNotFound(String)
	case transferRejected(String)
	case networkUnavailable
	case transferFailed(String)
	case transferCancelled
	case checksumMismatch(String)
	case invalidPayload(String)

	public var errorDescription: String? {
		switch self {
		case .initializationFailed(let details):
			return "Failed to initialize shared core: \(details)"
		case .peerNotFound(let identifier):
			return "Peer not found: \(identifier)"
		case .transferRejected(let reason):
			return "Transfer rejected: \(reason)"
		case .networkUnavailable:
			return "Local network interface unavailable"
		case .transferFailed(let details):
			return "Transfer failed: \(details)"
		case .transferCancelled:
			return "Transfer cancelled"
		case .checksumMismatch(let itemName):
			return "Integrity check failed for \(itemName)"
		case .invalidPayload(let details):
			return "Invalid payload: \(details)"
		}
	}
}
