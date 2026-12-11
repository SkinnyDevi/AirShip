import Combine
import Foundation

public enum CoreBridgeError: Error, LocalizedError, Equatable {
	case emptyPayload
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
		case .emptyPayload:
			return AirShipLocalization.string("Payload cannot be empty.")
		case .initializationFailed(let details):
			return AirShipLocalization.string("Failed to initialize shared core: \(details)")
		case .peerNotFound(let identifier):
			return AirShipLocalization.string("Peer not found: \(identifier)")
		case .transferRejected(let reason):
			return AirShipLocalization.string("Transfer rejected: \(reason)")
		case .networkUnavailable:
			return AirShipLocalization.string("Local network interface unavailable")
		case .transferFailed(let details):
			return AirShipLocalization.string("Transfer failed: \(details)")
		case .transferCancelled:
			return AirShipLocalization.string("Transfer cancelled")
		case .checksumMismatch(let itemName):
			return AirShipLocalization.string("Integrity check failed for \(itemName)")
		case .invalidPayload(let details):
			return AirShipLocalization.string("Invalid payload: \(details)")
		}
	}
}
