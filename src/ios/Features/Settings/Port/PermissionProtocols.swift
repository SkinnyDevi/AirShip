import AirShipDomain
import Foundation

public protocol PermissionStatusInspecting: Sendable {
	func currentStatus(for kind: AppPermissionKind) async -> AppPermissionStatus
	func requestAccess(for kind: AppPermissionKind) async -> AppPermissionStatus
}

public protocol SystemSettingsOpening: Sendable {
	@MainActor func openApplicationSettings() -> Bool
	@MainActor func openFilesFolder(at directoryURL: URL) -> Bool
}

extension SystemSettingsOpening {
	@MainActor public func openFilesFolder(at directoryURL: URL) -> Bool { false }
}
