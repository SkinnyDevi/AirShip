import Combine
import SwiftUI

// -----------------------------------------------------------------------------
// 1. AppearanceSettingsViewModel
// -----------------------------------------------------------------------------

@MainActor
public final class AppearanceSettingsViewModel: ObservableObject {
	@Published public private(set) var selectedMode: AppearanceMode

	public var preferredColorScheme: ColorScheme? {
		selectedMode.preferredColorScheme
	}

	private let preferencesStore: any AppearancePreferencesStoring
	private let onModeChanged: @MainActor (AppearanceMode) -> Void

	public init(
		preferencesStore: any AppearancePreferencesStoring,
		onModeChanged: @escaping @MainActor (AppearanceMode) -> Void = { _ in }
	) {
		self.preferencesStore = preferencesStore
		self.onModeChanged = onModeChanged
		self.selectedMode = preferencesStore.loadAppearanceMode()
	}

	public func selectMode(_ updatedMode: AppearanceMode) {
		guard updatedMode != selectedMode else { return }
		selectedMode = updatedMode
		preferencesStore.saveAppearanceMode(updatedMode)
		onModeChanged(updatedMode)
	}
}
