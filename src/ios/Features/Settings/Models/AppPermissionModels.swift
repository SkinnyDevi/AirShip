import Foundation

// -----------------------------------------------------------------------------
// 1. Permission Kinds & Status Enums
// -----------------------------------------------------------------------------

public enum AppPermissionKind: String, CaseIterable, Identifiable, Equatable, Sendable {
	case camera
	case files
	case bluetooth
	case localNetworkDiscovery

	public var id: String { rawValue }

	public var title: String {
		switch self {
		case .camera:
			return "Camera"
		case .files:
			return "Files"
		case .bluetooth:
			return "Bluetooth"
		case .localNetworkDiscovery:
			return "Local Network Discovery"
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
		}
	}

	public var opensDedicatedDetailView: Bool {
		self == .localNetworkDiscovery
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
			return "Allowed"
		case .notDetermined:
			return "Not Asked"
		case .denied:
			return "Denied"
		case .restricted:
			return "Restricted"
		case .unavailable:
			return "Unavailable"
		}
	}
}

public enum AppPermissionAction: Equatable, Sendable {
	case requestAccess
	case openSystemSettings
	case openDetailView
	case none
}

// -----------------------------------------------------------------------------
// 2. Pure Mapping Functions
// -----------------------------------------------------------------------------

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

// -----------------------------------------------------------------------------
// 3. Domain Row Snapshot
// -----------------------------------------------------------------------------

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
