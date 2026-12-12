import Foundation

public protocol SystemSettingsOpening: Sendable {
	@MainActor func openApplicationSettings() -> Bool
	@MainActor func openFilesFolder(at directoryURL: URL) -> Bool
}

extension SystemSettingsOpening {
	@MainActor public func openFilesFolder(at directoryURL: URL) -> Bool { false }
}
