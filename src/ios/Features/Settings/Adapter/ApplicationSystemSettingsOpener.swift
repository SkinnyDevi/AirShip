import Foundation

#if canImport(UIKit)
	import UIKit
#endif

public struct ApplicationSystemSettingsOpener: SystemSettingsOpening {
	public init() {}

	@MainActor
	public func openApplicationSettings() -> Bool {
		#if canImport(UIKit)
			guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else {
				return false
			}
			guard UIApplication.shared.canOpenURL(settingsURL) else {
				return false
			}
			UIApplication.shared.open(settingsURL)
			return true
		#else
			return false
		#endif
	}

	@MainActor
	public func openFilesFolder(at directoryURL: URL) -> Bool {
		#if canImport(UIKit)
			try? FileManager.default.createDirectory(
				at: directoryURL, withIntermediateDirectories: true)
			// The Files app resolves `shareddocuments://` URLs to folders inside this app's container.
			let filesURLString = directoryURL.absoluteString.replacingOccurrences(
				of: "file://", with: "shareddocuments://")
			guard let filesURL = URL(string: filesURLString) else {
				return false
			}
			UIApplication.shared.open(filesURL)
			return true
		#else
			return false
		#endif
	}
}
