import Foundation
import SwiftUI
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Test Fixtures & Constants
// -----------------------------------------------------------------------------

private enum AppearanceTestFixtures {
	static let corruptedThemeValue = "invalid_theme"
}

// -----------------------------------------------------------------------------
// 2. Test Doubles (In-Memory Store & Callback Recorder)
// -----------------------------------------------------------------------------

private final class InMemoryAppearancePreferencesStore: AppearancePreferencesStoring,
	@unchecked Sendable
{
	private let lock = NSLock()
	private var storedMode: AppearanceMode
	private var savedModesHistory: [AppearanceMode] = []

	init(initialMode: AppearanceMode = .auto) {
		self.storedMode = initialMode
	}

	func loadAppearanceMode() -> AppearanceMode {
		lock.withLock { storedMode }
	}

	func saveAppearanceMode(_ mode: AppearanceMode) {
		lock.withLock {
			storedMode = mode
			savedModesHistory.append(mode)
		}
	}

	func recordedSavedModes() -> [AppearanceMode] {
		lock.withLock { savedModesHistory }
	}
}

@MainActor
private final class AppearanceCallbackRecorder {
	private(set) var recordedModes: [AppearanceMode] = []

	func recordMode(_ mode: AppearanceMode) {
		recordedModes.append(mode)
	}
}

// -----------------------------------------------------------------------------
// 3. Appearance Mode & Adaptive Palette Unit Tests
// -----------------------------------------------------------------------------

final class AppearanceModeAndPaletteTests: XCTestCase {
	func testAppearanceModeOrderMetadataAndColorSchemeMapping() {
		XCTAssertEqual(AppearanceMode.allCases, [.auto, .light, .dark])
		XCTAssertEqual(AppearanceMode.allCases.map(\.title), ["Auto", "Light", "Dark"])
		for mode in AppearanceMode.allCases {
			XCTAssertFalse(mode.systemIconName.isEmpty)
		}
		XCTAssertNil(AppearanceMode.auto.preferredColorScheme)
		XCTAssertEqual(AppearanceMode.light.preferredColorScheme, .light)
		XCTAssertEqual(AppearanceMode.dark.preferredColorScheme, .dark)
	}

	func testResolvedAppearanceSchemeFollowsSystemOnlyInAutoMode() {
		XCTAssertEqual(resolvedAppearanceScheme(for: .auto, systemScheme: .light), .light)
		XCTAssertEqual(resolvedAppearanceScheme(for: .auto, systemScheme: .dark), .dark)
		XCTAssertEqual(resolvedAppearanceScheme(for: .light, systemScheme: .dark), .light)
		XCTAssertEqual(resolvedAppearanceScheme(for: .light, systemScheme: .light), .light)
		XCTAssertEqual(resolvedAppearanceScheme(for: .dark, systemScheme: .light), .dark)
		XCTAssertEqual(resolvedAppearanceScheme(for: .dark, systemScheme: .dark), .dark)
	}

	func testLightAndDarkPalettesHaveDistinctAdaptiveTokensAndReadableContrast() {
		let lightPalette = AirShipColorPalette.palette(for: .light)
		let darkPalette = AirShipColorPalette.palette(for: .dark)

		XCTAssertNotEqual(lightPalette, darkPalette)
		XCTAssertGreaterThan(lightPalette.primaryBackground.relativeLuminance, 0.8)
		XCTAssertLessThan(lightPalette.textPrimary.relativeLuminance, 0.1)
		XCTAssertLessThan(darkPalette.primaryBackground.relativeLuminance, 0.05)
		XCTAssertGreaterThan(darkPalette.textPrimary.relativeLuminance, 0.9)
		XCTAssertGreaterThan(lightPalette.onAccentForeground.relativeLuminance, 0.8)
		XCTAssertLessThan(darkPalette.onAccentForeground.relativeLuminance, 0.05)
	}
}

// -----------------------------------------------------------------------------
// 4. LocalAppearancePreferencesStore Persistence Tests
// -----------------------------------------------------------------------------

final class LocalAppearancePreferencesStoreTests: XCTestCase {
	private func makeIsolatedStore() -> (store: LocalAppearancePreferencesStore, suiteName: String) {
		let suiteName = "com.skdvcsm.airship.tests.appearance.\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults().removePersistentDomain(forName: suiteName)
		}
		return (LocalAppearancePreferencesStore(suiteName: suiteName), suiteName)
	}

	func testLoadAppearanceModeDefaultsToAutoWhenUnset() {
		let (store, _) = makeIsolatedStore()
		XCTAssertEqual(store.loadAppearanceMode(), .auto)
	}

	func testSaveAppearanceModePersistsAcrossInstances() {
		let (firstStore, suiteName) = makeIsolatedStore()
		for mode in [AppearanceMode.light, .dark, .auto] {
			firstStore.saveAppearanceMode(mode)
			let reloadedStore = LocalAppearancePreferencesStore(suiteName: suiteName)
			XCTAssertEqual(reloadedStore.loadAppearanceMode(), mode)
		}
	}

	func testCorruptedStoredRawValueFallsBackToAuto() throws {
		let (store, suiteName) = makeIsolatedStore()
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
		defaults.set(
			AppearanceTestFixtures.corruptedThemeValue, forKey: AppearanceStorageKeys.appearanceMode)

		XCTAssertEqual(store.loadAppearanceMode(), .auto)
	}
}

// -----------------------------------------------------------------------------
// 5. AppearanceSettingsViewModel Unit Tests
// -----------------------------------------------------------------------------

@MainActor
final class AppearanceSettingsViewModelTests: XCTestCase {
	private func makeSystemUnderTest(
		initialMode: AppearanceMode = .auto
	) -> (
		viewModel: AppearanceSettingsViewModel,
		store: InMemoryAppearancePreferencesStore,
		recorder: AppearanceCallbackRecorder
	) {
		let store = InMemoryAppearancePreferencesStore(initialMode: initialMode)
		let recorder = AppearanceCallbackRecorder()
		let viewModel = AppearanceSettingsViewModel(
			preferencesStore: store,
			onModeChanged: { updatedMode in
				recorder.recordMode(updatedMode)
			}
		)
		return (viewModel, store, recorder)
	}

	func testInitLoadsStoredModeAndExposesPreferredColorScheme() {
		let lightContext = makeSystemUnderTest(initialMode: .light)
		XCTAssertEqual(lightContext.viewModel.selectedMode, .light)
		XCTAssertEqual(lightContext.viewModel.selectedMode.preferredColorScheme, .light)

		let autoContext = makeSystemUnderTest(initialMode: .auto)
		XCTAssertEqual(autoContext.viewModel.selectedMode, .auto)
		XCTAssertNil(autoContext.viewModel.selectedMode.preferredColorScheme)
	}

	func testSelectModePersistsUpdatesPreferredColorSchemeAndNotifiesCallback() {
		let context = makeSystemUnderTest(initialMode: .auto)

		context.viewModel.selectMode(.light)
		XCTAssertEqual(context.viewModel.selectedMode, .light)
		XCTAssertEqual(context.viewModel.selectedMode.preferredColorScheme, .light)

		context.viewModel.selectMode(.dark)
		XCTAssertEqual(context.viewModel.selectedMode, .dark)
		XCTAssertEqual(context.viewModel.selectedMode.preferredColorScheme, .dark)

		context.viewModel.selectMode(.auto)
		XCTAssertEqual(context.viewModel.selectedMode, .auto)
		XCTAssertNil(context.viewModel.selectedMode.preferredColorScheme)

		XCTAssertEqual(context.store.recordedSavedModes(), [.light, .dark, .auto])
		XCTAssertEqual(context.recorder.recordedModes, [.light, .dark, .auto])
	}

	func testSelectingCurrentModeIsIdempotent() {
		let context = makeSystemUnderTest(initialMode: .dark)
		context.viewModel.selectMode(.dark)

		XCTAssertEqual(context.viewModel.selectedMode, .dark)
		XCTAssertTrue(context.store.recordedSavedModes().isEmpty)
		XCTAssertTrue(context.recorder.recordedModes.isEmpty)
	}
}

// -----------------------------------------------------------------------------
// 6. Root SettingsViewModel Appearance Synchronization Tests
// -----------------------------------------------------------------------------

@MainActor
final class SettingsViewModelAppearanceSyncTests: XCTestCase {
	func testSettingsViewModelLoadsAndSynchronizesAppearanceModeChanges() {
		let bridge = MockCoreBridge()
		let store = InMemoryAppearancePreferencesStore(initialMode: .light)
		let settingsViewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			appearanceStore: store
		)

		XCTAssertEqual(settingsViewModel.selectedAppearanceMode, .light)
		XCTAssertEqual(settingsViewModel.selectedAppearanceMode.preferredColorScheme, .light)

		settingsViewModel.appearanceViewModel.selectMode(.dark)
		XCTAssertEqual(settingsViewModel.selectedAppearanceMode, .dark)
		XCTAssertEqual(settingsViewModel.selectedAppearanceMode.preferredColorScheme, .dark)

		settingsViewModel.appearanceViewModel.selectMode(.auto)
		XCTAssertEqual(settingsViewModel.selectedAppearanceMode, .auto)
		XCTAssertNil(settingsViewModel.selectedAppearanceMode.preferredColorScheme)
		XCTAssertEqual(store.recordedSavedModes(), [.dark, .auto])
	}
}
