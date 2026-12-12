import AirShipDomain
import Foundation

public enum AppPermissionKind: String, CaseIterable, Identifiable, Equatable, Sendable {
	case camera
	case files
	case bluetooth
	case localNetworkDiscovery
	case language

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .camera:
			return AirShipLocalization.string("Camera")
		case .files:
			return AirShipLocalization.string("Files")
		case .bluetooth:
			return AirShipLocalization.string("Bluetooth")
		case .localNetworkDiscovery:
			return AirShipLocalization.string("Local Network Discovery")
		case .language:
			return AirShipLocalization.string("Language")
		}
	}

	public var systemIconName: String {
		switch self {
		case .camera:
			return "camera.fill"
		case .files:
			return "folder.fill"
		case .bluetooth:
			return "dot.radiowaves.left.and.right"
		case .localNetworkDiscovery:
			return "wifi"
		case .language:
			return "globe"
		}
	}

	public var opensDedicatedDetailView: Bool {
		self == .localNetworkDiscovery
	}

	public var showsStatusBadge: Bool {
		self != .language
	}
}

public enum AppPermissionStatus: Equatable, Sendable {
	case authorized
	case notDetermined
	case denied
	case restricted
	case unavailable

	public var displayLabel: String {
		switch self {
		case .authorized:
			return AirShipLocalization.string("Allowed")
		case .notDetermined:
			return AirShipLocalization.string("Not Asked")
		case .denied:
			return AirShipLocalization.string("Denied")
		case .restricted:
			return AirShipLocalization.string("Restricted")
		case .unavailable:
			return AirShipLocalization.string("Unavailable")
		}
	}
}

public enum AppPermissionAction: Equatable, Sendable {
	case requestAccess
	case openSystemSettings
	case openFilesFolder
	case openDetailView
	case none
}

public func mapLocalNetworkStateToPermissionStatus(_ state: NetworkInterfaceState)
	-> AppPermissionStatus
{
	switch state {
	case .active:
		return .authorized
	case .starting, .reconnecting, .waitingForPermission:
		return .notDetermined
	case .failed(_, let isRecoverable):
		return isRecoverable ? .unavailable : .denied
	case .stopped:
		return .unavailable
	}
}

public func resolvedPermissionAction(
	for kind: AppPermissionKind,
	status: AppPermissionStatus
) -> AppPermissionAction {
	if kind == .localNetworkDiscovery {
		return .openDetailView
	}

	if kind == .files {
		return .openFilesFolder
	}

	if kind == .language {
		return .openSystemSettings
	}

	switch status {
	case .notDetermined:
		return .requestAccess
	case .denied:
		return .openSystemSettings
	case .authorized, .restricted, .unavailable:
		return .none
	}
}

public struct AppPermissionItem: Identifiable, Equatable, Sendable {
	public let kind: AppPermissionKind
	public let status: AppPermissionStatus
	public let detailSummary: String

	public var id: AppPermissionKind { kind }

	public var primaryAction: AppPermissionAction {
		resolvedPermissionAction(for: kind, status: status)
	}

	public init(kind: AppPermissionKind, status: AppPermissionStatus, detailSummary: String) {
		self.kind = kind
		self.status = status
		self.detailSummary = detailSummary
	}

	public func updating(status: AppPermissionStatus, detailSummary: String) -> AppPermissionItem {
		AppPermissionItem(kind: kind, status: status, detailSummary: detailSummary)
	}
}
