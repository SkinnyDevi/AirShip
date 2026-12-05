import Foundation

// -----------------------------------------------------------------------------
// 1. Appearance Preferences Storage Protocols (ISP / DIP)
// -----------------------------------------------------------------------------

public protocol AppearancePreferencesReading: Sendable {
	func loadAppearanceMode() -> AppearanceMode
}

public protocol AppearancePreferencesWriting: Sendable {
	func saveAppearanceMode(_ mode: AppearanceMode)
}

public typealias AppearancePreferencesStoring = AppearancePreferencesReading & AppearancePreferencesWriting
