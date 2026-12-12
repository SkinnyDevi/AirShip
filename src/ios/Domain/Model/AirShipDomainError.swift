import Foundation

public enum AirShipDomainError: Error, LocalizedError, Equatable, Sendable {
	case emptyPayload
	case initializationFailed(String)
	case peerNotFound(String)
	case transferRejected(String)
	case networkUnavailable
	case transferFailed(String)
	case transferCancelled
	case checksumMismatch(String)
	case invalidPayload(String)
	case invalidInput(String)
	case authenticationRequired
	case storageFailure(String)
	case unknown(String)

	public var errorDescription: String? {
		if let transferDescription = transferErrorDescription {
			return transferDescription
		}
		return systemErrorDescription
	}

	private var transferErrorDescription: String? {
		switch self {
		case .emptyPayload:
			return "Payload cannot be empty."
		case .peerNotFound(let identifier):
			return "Peer not found: \(identifier)"
		case .transferRejected(let reason):
			return "Transfer rejected: \(reason)"
		case .transferFailed(let details):
			return "Transfer failed: \(details)"
		case .transferCancelled:
			return "Transfer cancelled"
		case .checksumMismatch(let itemName):
			return "Integrity check failed for \(itemName)"
		case .invalidPayload(let details):
			return "Invalid payload: \(details)"
		default:
			return nil
		}
	}

	private var systemErrorDescription: String {
		switch self {
		case .initializationFailed(let details):
			return "Failed to initialize shared core: \(details)"
		case .networkUnavailable:
			return "Local network interface unavailable"
		case .invalidInput(let details):
			return "Invalid input: \(details)"
		case .authenticationRequired:
			return "Sign in to manage trusted peers and automatic downloads."
		case .storageFailure(let details):
			return "Storage error: \(details)"
		case .unknown(let details):
			return details
		default:
			return "Unexpected domain error"
		}
	}
}
