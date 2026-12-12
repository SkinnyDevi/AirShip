import Foundation

public enum NetworkInterfaceState: Equatable, Sendable {
	case starting
	case active
	case waitingForPermission
	case reconnecting(attempt: Int)
	case failed(reason: String, isRecoverable: Bool)
	case stopped

	public var statusDescription: String {
		switch self {
		case .starting:
			return AirShipLocalization.string("Starting Local Network...")
		case .active:
			return AirShipLocalization.string("Wi-Fi LAN Active")
		case .waitingForPermission:
			return AirShipLocalization.string("Waiting for Local Network Permission")
		case .reconnecting(let attempt):
			return AirShipLocalization.string("Reconnecting Local Network (Attempt \(attempt))...")
		case .failed(let reason, _):
			return AirShipLocalization.string("Listener Error: \(reason)")
		case .stopped:
			return AirShipLocalization.string("Stopped")
		}
	}

	public var isHealthy: Bool {
		return self == .active
	}

	public var isRecoverableFailure: Bool {
		guard case .failed(_, let isRecoverable) = self else {
			return false
		}
		return isRecoverable
	}

	public var requiresRestartOnResume: Bool {
		switch self {
		case .failed, .stopped:
			return true
		case .starting, .active, .waitingForPermission, .reconnecting:
			return false
		}
	}
}
