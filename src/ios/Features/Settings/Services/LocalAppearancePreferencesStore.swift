import Foundation

// -----------------------------------------------------------------------------
// 1. Storage Key Constants
// -----------------------------------------------------------------------------

public enum AppearanceStorageKeys {
	public static let defaultSuiteName = "com.skdvcsm.airship.appearance"
	internal static let appearanceMode = "airship.appearance.mode"
}

// -----------------------------------------------------------------------------
// 2. UserDefaults-Backed Appearance Store
// -----------------------------------------------------------------------------

public final class LocalAppearancePreferencesStore: AppearancePreferencesStoring, @unchecked Sendable {
	private let lock = NSLock()
	private let defaultsSuiteName: String

	public init(suiteName: String = AppearanceStorageKeys.defaultSuiteName) {
		self.defaultsSuiteName = suiteName
	}

	public func loadAppearanceMode() -> AppearanceMode {
		lock.withLock {
			let defaults = resolvedUserDefaults()
			guard let rawValue = defaults.string(forKey: AppearanceStorageKeys.appearanceMode) else {
				return .auto
			}
			return AppearanceMode(rawValue: rawValue) ?? .auto
		}
	}

	public func saveAppearanceMode(_ mode: AppearanceMode) {
		lock.withLock {
			let defaults = resolvedUserDefaults()
			defaults.set(mode.rawValue, forKey: AppearanceStorageKeys.appearanceMode)
		}
	}

	private func resolvedUserDefaults() -> UserDefaults {
		UserDefaults(suiteName: defaultsSuiteName) ?? .standard
	}
}
