import Foundation

// -----------------------------------------------------------------------------
// 1. Permission Inspection & System Settings Protocols (ISP / DIP)
// -----------------------------------------------------------------------------

public protocol PermissionStatusInspecting: Sendable {
	func currentStatus(for kind: AppPermissionKind) async -> AppPermissionStatus
	func requestAccess(for kind: AppPermissionKind) async -> AppPermissionStatus
}

public protocol SystemSettingsOpening: Sendable {
	@MainActor func openApplicationSettings() -> Bool
}
