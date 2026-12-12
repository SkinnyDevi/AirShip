import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Test Fixtures & Constants
// -----------------------------------------------------------------------------

private enum PermissionsTestFixtures {
	static let initialFingerprint = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	static let regeneratedFingerprint = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
	static let customSaveLocation = "Files / AirShip / CustomDownloads"
}

// -----------------------------------------------------------------------------
// 2. Test Doubles (Stubs, Spies & Recorders)
// -----------------------------------------------------------------------------

private final class StubPermissionInspector: PermissionStatusInspecting, @unchecked Sendable {
	private let lock = NSLock()
	private var statusesByKind: [AppPermissionKind: AppPermissionStatus]
	private var requestResultsByKind: [AppPermissionKind: AppPermissionStatus]
	private var requestedKinds: [AppPermissionKind] = []

	init(
		statusesByKind: [AppPermissionKind: AppPermissionStatus] = [
			.camera: .authorized,
			.files: .authorized,
			.bluetooth: .notDetermined,
			.localNetworkDiscovery: .authorized,
			.language: .authorized,
		],
		requestResultsByKind: [AppPermissionKind: AppPermissionStatus] = [:]
	) {
		self.statusesByKind = statusesByKind
		self.requestResultsByKind = requestResultsByKind
	}

	func currentStatus(for kind: AppPermissionKind) async -> AppPermissionStatus {
		lock.withLock {
			statusesByKind[kind] ?? .notDetermined
		}
	}

	func requestAccess(for kind: AppPermissionKind) async -> AppPermissionStatus {
		lock.withLock {
			requestedKinds.append(kind)
			let resolved = requestResultsByKind[kind] ?? statusesByKind[kind] ?? .denied
			statusesByKind[kind] = resolved
			return resolved
		}
	}

	func setStatus(_ status: AppPermissionStatus, for kind: AppPermissionKind) {
		lock.withLock { statusesByKind[kind] = status }
	}

	func setRequestResult(_ status: AppPermissionStatus, for kind: AppPermissionKind) {
		lock.withLock { requestResultsByKind[kind] = status }
	}

	func recordedRequestedKinds() -> [AppPermissionKind] {
		lock.withLock { requestedKinds }
	}
}

private final class SpySystemSettingsOpener: SystemSettingsOpening, @unchecked Sendable {
	private let lock = NSLock()
	private var shouldSucceed: Bool
	private var openCallCount = 0
	private var openFilesFolderCallCount = 0

	init(shouldSucceed: Bool = true) {
		self.shouldSucceed = shouldSucceed
	}

	@MainActor
	func openApplicationSettings() -> Bool {
		lock.withLock {
			openCallCount += 1
			return shouldSucceed
		}
	}

	@MainActor
	func openFilesFolder(at directoryURL: URL) -> Bool {
		lock.withLock {
			openFilesFolderCallCount += 1
			return shouldSucceed
		}
	}

	func recordedOpenFilesFolderCallCount() -> Int {
		lock.withLock { openFilesFolderCallCount }
	}

	func setShouldSucceed(_ value: Bool) {
		lock.withLock { shouldSucceed = value }
	}

	func recordedOpenCallCount() -> Int {
		lock.withLock { openCallCount }
	}
}

private final class FakeNetworkDiscoveryController: NetworkDiscoveryControlling, @unchecked Sendable {
	private let lock = NSLock()
	private var networkState: NetworkInterfaceState
	private var certificateFingerprint: String
	private var statusContinuations: [UUID: AsyncStream<NetworkInterfaceState>.Continuation] = [:]
	private var restartCallCount = 0
	private var resetIdentityCallCount = 0
	private var configuredRestartError: Error?
	private var configuredResetError: Error?

	init(
		initialState: NetworkInterfaceState = .active,
		initialFingerprint: String = PermissionsTestFixtures.initialFingerprint
	) {
		self.networkState = initialState
		self.certificateFingerprint = initialFingerprint
	}

	func currentNetworkStatusDescription() -> String {
		lock.withLock { networkState.statusDescription }
	}

	func currentCertificateFingerprint() -> String {
		lock.withLock { certificateFingerprint }
	}

	func observeNetworkStatus() -> AsyncStream<NetworkInterfaceState> {
		let subscriptionId = UUID()
		let initial = lock.withLock { networkState }
		return AsyncStream { continuation in
			self.registerStatusContinuation(id: subscriptionId, continuation: continuation)
			continuation.yield(initial)
			continuation.onTermination = { [weak self] _ in
				self?.removeStatusContinuation(id: subscriptionId)
			}
		}
	}

	func restartNetworkInterface() async throws {
		if let pendingError = lock.withLock({ configuredRestartError }) {
			throw pendingError
		}
		lock.withLock {
			restartCallCount += 1
			networkState = .active
		}
		broadcastCurrentState()
	}

	func resetLocalIdentity() async throws {
		if let pendingError = lock.withLock({ configuredResetError }) {
			throw pendingError
		}
		lock.withLock {
			resetIdentityCallCount += 1
			certificateFingerprint = PermissionsTestFixtures.regeneratedFingerprint
		}
	}

	func emitNetworkState(_ state: NetworkInterfaceState) {
		lock.withLock { networkState = state }
		broadcastCurrentState()
	}

	func setRestartError(_ error: Error?) {
		lock.withLock { configuredRestartError = error }
	}

	func setResetError(_ error: Error?) {
		lock.withLock { configuredResetError = error }
	}

	func recordedRestartCallCount() -> Int {
		lock.withLock { restartCallCount }
	}

	func recordedResetIdentityCallCount() -> Int {
		lock.withLock { resetIdentityCallCount }
	}

	private func registerStatusContinuation(
		id: UUID,
		continuation: AsyncStream<NetworkInterfaceState>.Continuation
	) {
		lock.withLock { statusContinuations[id] = continuation }
	}

	private func removeStatusContinuation(id: UUID) {
		_ = lock.withLock { statusContinuations.removeValue(forKey: id) }
	}

	private func broadcastCurrentState() {
		let (currentState, continuations) = lock.withLock {
			(networkState, Array(statusContinuations.values))
		}
		for continuation in continuations {
			continuation.yield(currentState)
		}
	}
}

@MainActor
private final class NetworkCallbackRecorder {
	private(set) var observedStates: [NetworkInterfaceState] = []
	private(set) var identityResetCount = 0

	func recordState(_ state: NetworkInterfaceState) {
		observedStates.append(state)
	}

	func recordIdentityReset() {
		identityResetCount += 1
	}
}

// -----------------------------------------------------------------------------
// 3. Pure Mapping & Model Unit Tests
// -----------------------------------------------------------------------------

final class AppPermissionModelTests: XCTestCase {
	func testPermissionKindsOrderAndMetadata() {
		XCTAssertEqual(
			AppPermissionKind.allCases,
			[.camera, .files, .bluetooth, .localNetworkDiscovery, .language]
		)
		for kind in AppPermissionKind.allCases {
			XCTAssertFalse(kind.title.isEmpty)
			XCTAssertFalse(kind.systemIconName.isEmpty)
			XCTAssertEqual(kind.opensDedicatedDetailView, kind == .localNetworkDiscovery)
			XCTAssertEqual(kind.showsStatusBadge, kind != .language)
		}
	}

	func testMapLocalNetworkStateToPermissionStatus() {
		XCTAssertEqual(mapLocalNetworkStateToPermissionStatus(.active), .authorized)
		XCTAssertEqual(mapLocalNetworkStateToPermissionStatus(.starting), .notDetermined)
		XCTAssertEqual(mapLocalNetworkStateToPermissionStatus(.reconnecting(attempt: 1)), .notDetermined)
		XCTAssertEqual(mapLocalNetworkStateToPermissionStatus(.waitingForPermission), .notDetermined)
		XCTAssertEqual(
			mapLocalNetworkStateToPermissionStatus(
				.failed(reason: "Local Network permission denied", isRecoverable: false)
			),
			.denied
		)
		XCTAssertEqual(
			mapLocalNetworkStateToPermissionStatus(
				.failed(reason: "DefunctConnection", isRecoverable: true)
			),
			.unavailable
		)
		XCTAssertEqual(mapLocalNetworkStateToPermissionStatus(.stopped), .unavailable)
	}

	func testResolvedPermissionActionRules() {
		for status in [AppPermissionStatus.authorized, .notDetermined, .denied, .restricted, .unavailable] {
			XCTAssertEqual(resolvedPermissionAction(for: .localNetworkDiscovery, status: status), .openDetailView)
			XCTAssertEqual(resolvedPermissionAction(for: .files, status: status), .openFilesFolder)
			XCTAssertEqual(resolvedPermissionAction(for: .language, status: status), .openSystemSettings)
		}

		XCTAssertEqual(resolvedPermissionAction(for: .camera, status: .notDetermined), .requestAccess)
		XCTAssertEqual(resolvedPermissionAction(for: .camera, status: .denied), .openSystemSettings)
		XCTAssertEqual(resolvedPermissionAction(for: .camera, status: .authorized), .none)
		XCTAssertEqual(resolvedPermissionAction(for: .bluetooth, status: .notDetermined), .requestAccess)
		XCTAssertEqual(resolvedPermissionAction(for: .bluetooth, status: .denied), .openSystemSettings)
		XCTAssertEqual(resolvedPermissionAction(for: .bluetooth, status: .restricted), .none)
		XCTAssertEqual(resolvedPermissionAction(for: .bluetooth, status: .unavailable), .none)
	}
}

// -----------------------------------------------------------------------------
// 4. PermissionsViewModel Unit Tests
// -----------------------------------------------------------------------------

@MainActor
final class PermissionsViewModelTests: XCTestCase {
	private func makeSystemUnderTest(
		inspector: StubPermissionInspector = StubPermissionInspector(),
		settingsOpener: SpySystemSettingsOpener = SpySystemSettingsOpener(),
		downloadDestinationPath: String = PermissionsTestFixtures.customSaveLocation
	) -> (
		viewModel: PermissionsViewModel,
		inspector: StubPermissionInspector,
		settingsOpener: SpySystemSettingsOpener
	) {
		let viewModel = PermissionsViewModel(
			inspector: inspector,
			settingsOpener: settingsOpener,
			downloadDestinationPath: downloadDestinationPath
		)
		return (viewModel, inspector, settingsOpener)
	}

	func testRefreshPermissionsPopulatesAllKindsInOrder() async throws {
		let context = makeSystemUnderTest()
		await context.viewModel.refreshPermissions()

		XCTAssertFalse(context.viewModel.isRefreshing)
		XCTAssertEqual(context.viewModel.permissionItems.map(\.kind), AppPermissionKind.allCases)
		XCTAssertEqual(context.viewModel.permissionItems[0].status, .authorized)
		XCTAssertEqual(context.viewModel.permissionItems[2].status, .notDetermined)

		let filesItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .files })
		)
		XCTAssertTrue(filesItem.detailSummary.contains(PermissionsTestFixtures.customSaveLocation))
	}

	func testHandlePrimaryActionRequestsNotDeterminedPermissionAndUpdatesRow() async throws {
		let inspector = StubPermissionInspector(
			statusesByKind: [
				.camera: .notDetermined,
				.files: .authorized,
				.bluetooth: .authorized,
				.localNetworkDiscovery: .authorized,
			],
			requestResultsByKind: [.camera: .authorized]
		)
		let context = makeSystemUnderTest(inspector: inspector)
		await context.viewModel.refreshPermissions()

		let cameraItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .camera })
		)
		await context.viewModel.handlePrimaryAction(for: cameraItem)

		XCTAssertEqual(context.inspector.recordedRequestedKinds(), [.camera])
		XCTAssertEqual(context.viewModel.permissionItems.first?.status, .authorized)
		XCTAssertNotNil(context.viewModel.statusBannerMessage)
		XCTAssertNil(context.viewModel.errorMessage)
	}

	func testHandlePrimaryActionRecordsGuidanceWhenPermissionDeniedAfterRequest() async throws {
		let inspector = StubPermissionInspector(
			statusesByKind: [
				.camera: .authorized,
				.files: .authorized,
				.bluetooth: .notDetermined,
				.localNetworkDiscovery: .authorized,
			],
			requestResultsByKind: [.bluetooth: .denied]
		)
		let context = makeSystemUnderTest(inspector: inspector)
		await context.viewModel.refreshPermissions()

		let bluetoothItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .bluetooth })
		)
		await context.viewModel.handlePrimaryAction(for: bluetoothItem)

		let updatedItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .bluetooth })
		)
		XCTAssertEqual(updatedItem.status, .denied)
		XCTAssertEqual(updatedItem.primaryAction, .openSystemSettings)
		XCTAssertNotNil(context.viewModel.statusBannerMessage)
	}

	func testHandlePrimaryActionOpensSystemSettingsForDeniedAndFilesRows() async throws {
		let inspector = StubPermissionInspector(statusesByKind: [
			.camera: .denied,
			.files: .authorized,
			.bluetooth: .authorized,
			.localNetworkDiscovery: .authorized,
		])
		let context = makeSystemUnderTest(inspector: inspector)
		await context.viewModel.refreshPermissions()

		let cameraItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .camera })
		)
		await context.viewModel.handlePrimaryAction(for: cameraItem)
		XCTAssertEqual(context.settingsOpener.recordedOpenCallCount(), 1)

		let filesItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .files })
		)
		context.settingsOpener.setShouldSucceed(false)
		await context.viewModel.handlePrimaryAction(for: filesItem)
		XCTAssertEqual(context.settingsOpener.recordedOpenCallCount(), 1)
		XCTAssertEqual(context.settingsOpener.recordedOpenFilesFolderCallCount(), 1)
		XCTAssertNotNil(context.viewModel.errorMessage)
	}

	func testHandlePrimaryActionOpensSystemSettingsForLanguageRow() async throws {
		let context = makeSystemUnderTest()
		await context.viewModel.refreshPermissions()

		let languageItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .language })
		)
		XCTAssertEqual(languageItem.primaryAction, .openSystemSettings)
		XCTAssertFalse(languageItem.kind.showsStatusBadge)

		await context.viewModel.handlePrimaryAction(for: languageItem)
		XCTAssertEqual(context.settingsOpener.recordedOpenCallCount(), 1)
		XCTAssertNil(context.viewModel.errorMessage)
	}

	func testUpdateLocalNetworkStateRefreshesLocalNetworkRowLive() async throws {
		let context = makeSystemUnderTest()
		await context.viewModel.refreshPermissions()

		let deniedState = NetworkInterfaceState.failed(
			reason: "Local Network permission denied",
			isRecoverable: false
		)
		context.viewModel.updateLocalNetworkState(deniedState)

		let networkItem = try XCTUnwrap(
			context.viewModel.permissionItems.first(where: { $0.kind == .localNetworkDiscovery })
		)
		XCTAssertEqual(networkItem.status, .denied)
		XCTAssertEqual(networkItem.detailSummary, deniedState.statusDescription)
		XCTAssertEqual(networkItem.primaryAction, .openDetailView)
	}

	func testDismissFeedbackClearsBannerAndError() async throws {
		let inspector = StubPermissionInspector(
			statusesByKind: [.camera: .notDetermined, .files: .authorized],
			requestResultsByKind: [.camera: .authorized]
		)
		let context = makeSystemUnderTest(inspector: inspector)
		context.settingsOpener.setShouldSucceed(false)
		await context.viewModel.refreshPermissions()

		let cameraItem = try XCTUnwrap(context.viewModel.permissionItems.first(where: { $0.kind == .camera }))
		await context.viewModel.handlePrimaryAction(for: cameraItem)
		XCTAssertNotNil(context.viewModel.statusBannerMessage)

		let filesItem = try XCTUnwrap(context.viewModel.permissionItems.first(where: { $0.kind == .files }))
		await context.viewModel.handlePrimaryAction(for: filesItem)
		XCTAssertNotNil(context.viewModel.errorMessage)

		context.viewModel.dismissFeedback()
		XCTAssertNil(context.viewModel.statusBannerMessage)
		XCTAssertNil(context.viewModel.errorMessage)
	}
}

// -----------------------------------------------------------------------------
// 5. LocalNetworkDiscoveryViewModel Unit Tests
// -----------------------------------------------------------------------------

@MainActor
final class LocalNetworkDiscoveryViewModelTests: XCTestCase {
	private func makeSystemUnderTest(
		controller: FakeNetworkDiscoveryController = FakeNetworkDiscoveryController(),
		settingsOpener: SpySystemSettingsOpener = SpySystemSettingsOpener()
	) -> (
		viewModel: LocalNetworkDiscoveryViewModel,
		controller: FakeNetworkDiscoveryController,
		settingsOpener: SpySystemSettingsOpener
	) {
		let viewModel = LocalNetworkDiscoveryViewModel(
			networkController: controller,
			settingsOpener: settingsOpener
		)
		return (viewModel, controller, settingsOpener)
	}

	func testObservesLiveNetworkStatusUpdates() async throws {
		let context = makeSystemUnderTest()
		let observerTask = Task { await context.viewModel.startObservingNetworkStatus() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		XCTAssertEqual(context.viewModel.networkInterfaceState, .active)

		let defunctState = NetworkInterfaceState.failed(reason: "DefunctConnection", isRecoverable: true)
		context.controller.emitNetworkState(defunctState)
		let defunctDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < defunctDeadline,
			context.viewModel.networkInterfaceState != defunctState
		{
			try await Task.sleep(for: .milliseconds(10))
		}

		XCTAssertEqual(context.viewModel.networkInterfaceState, defunctState)
		XCTAssertEqual(context.viewModel.networkStatusDescription, defunctState.statusDescription)

		context.controller.emitNetworkState(.active)
		let activeDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < activeDeadline,
			context.viewModel.networkInterfaceState != .active
		{
			try await Task.sleep(for: .milliseconds(10))
		}
		XCTAssertEqual(context.viewModel.networkInterfaceState, .active)
	}

	func testPerformReconnectSuccessAndFailureUpdatesActionMessage() async {
		let context = makeSystemUnderTest()
		await context.viewModel.performReconnectNetworkInterface()

		XCTAssertEqual(context.controller.recordedRestartCallCount(), 1)
		XCTAssertEqual(context.viewModel.networkActionMessage, "Network interface restarted")
		XCTAssertFalse(context.viewModel.isReconnectingInterface)

		context.controller.setRestartError(CoreBridgeError.networkUnavailable)
		await context.viewModel.performReconnectNetworkInterface()

		XCTAssertEqual(
			context.viewModel.networkActionMessage,
			CoreBridgeError.networkUnavailable.errorDescription
		)
		XCTAssertFalse(context.viewModel.isReconnectingInterface)
	}

	func testPerformResetCertificateIdentityRefreshesFingerprint() async {
		let context = makeSystemUnderTest()
		await context.viewModel.performResetCertificateIdentity()

		XCTAssertEqual(context.controller.recordedResetIdentityCallCount(), 1)
		XCTAssertEqual(
			context.viewModel.certificateFingerprint,
			PermissionsTestFixtures.regeneratedFingerprint
		)
		XCTAssertEqual(context.viewModel.identityStatusMessage, "Identity regenerated")

		context.controller.setResetError(CoreBridgeError.initializationFailed("Keychain locked"))
		await context.viewModel.performResetCertificateIdentity()

		XCTAssertEqual(
			context.viewModel.identityStatusMessage,
			CoreBridgeError.initializationFailed("Keychain locked").errorDescription
		)
	}

	func testOpenLocalNetworkSettingsInvokesOpenerAndReportsFailure() {
		let context = makeSystemUnderTest()
		context.viewModel.openLocalNetworkSettings()
		XCTAssertEqual(context.settingsOpener.recordedOpenCallCount(), 1)
		XCTAssertNil(context.viewModel.networkActionMessage)

		context.settingsOpener.setShouldSucceed(false)
		context.viewModel.openLocalNetworkSettings()
		XCTAssertEqual(context.settingsOpener.recordedOpenCallCount(), 2)
		XCTAssertNotNil(context.viewModel.networkActionMessage)
	}
}
