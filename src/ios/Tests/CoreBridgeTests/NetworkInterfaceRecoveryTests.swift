import Foundation
import Network
import XCTest

@testable import AirShipDomain
@testable import AirShipCoreBridge
@testable import FeatureTransfer
@testable import FeatureSettings
import AirShipTestSupport
@testable import AirShipLegacyNative

// -----------------------------------------------------------------------------
// 1. Test Doubles
// -----------------------------------------------------------------------------

private actor FakeNetworkPathMonitor: NetworkPathMonitoring {
	private var eventHandler: (@Sendable (NetworkPathEvent) -> Void)?
	private(set) var startCallCount = 0
	private(set) var stopCallCount = 0

	func startMonitoring(onEvent: @escaping @Sendable (NetworkPathEvent) -> Void) async {
		startCallCount += 1
		eventHandler = onEvent
	}

	func stopMonitoring() async {
		stopCallCount += 1
		eventHandler = nil
	}

	func emit(_ event: NetworkPathEvent) {
		eventHandler?(event)
	}
}

private actor RecordingRecoveryDelayScheduler: RecoveryDelayScheduling {
	private(set) var recordedDelays: [UInt64] = []

	func sleep(nanoseconds: UInt64) async throws {
		recordedDelays.append(nanoseconds)
		await Task.yield()
		try Task.checkCancellation()
	}

	func recordedDelayCount() -> Int {
		return recordedDelays.count
	}
}

private actor AttemptRecorder {
	private(set) var attempts: [Int] = []

	func record(attempt: Int) {
		attempts.append(attempt)
	}

	func recordedAttempts() -> [Int] {
		return attempts
	}
}

private actor FakeBonjourPortAdvertiser: BonjourPortAdvertising {
	private var stateHandler: (@Sendable (NetworkInterfaceState) -> Void)?
	private var shouldEmitActiveOnStart = true
	private var shouldThrowOnStart = false
	private(set) var startCount = 0
	private(set) var stopCount = 0
	private(set) var lastAdvertisedPort: UInt16?

	func setAutoActiveOnStart(_ enabled: Bool) {
		shouldEmitActiveOnStart = enabled
	}

	func setThrowOnStart(_ shouldThrow: Bool) {
		shouldThrowOnStart = shouldThrow
	}

	func startAdvertising(
		identity: LocalDeviceIdentity,
		port: UInt16,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws {
		startCount += 1
		lastAdvertisedPort = port
		stateHandler = onStateChange
		if shouldThrowOnStart {
			throw CoreBridgeError.networkUnavailable
		}
		if shouldEmitActiveOnStart {
			onStateChange(.active)
		}
	}

	func stopAdvertising() async {
		stopCount += 1
		stateHandler = nil
		lastAdvertisedPort = nil
	}

	func currentAdvertisedPort() async -> UInt16? {
		return lastAdvertisedPort
	}

	func emitState(_ state: NetworkInterfaceState) {
		stateHandler?(state)
	}
}

private actor FakePeerBrowser: PeerBrowserProtocol {
	private var failureHandler: (@Sendable (NetworkInterfaceState) -> Void)?
	private(set) var startCount = 0
	private(set) var stopCount = 0

	func startBrowsing(
		localUserNameId: String,
		onPeersChanged: @escaping @Sendable ([DiscoveredPeerRecord]) -> Void,
		onFailure: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async {
		startCount += 1
		failureHandler = onFailure
		onPeersChanged([])
	}

	func stopBrowsing() async {
		stopCount += 1
		failureHandler = nil
	}

	func currentDiscoveredPeers() async -> [DiscoveredPeerRecord] {
		return []
	}

	func endpoint(forPeerId peerId: String) async -> NWEndpoint? {
		return nil
	}

	func emitFailure(_ failureState: NetworkInterfaceState) {
		failureHandler?(failureState)
	}
}

private final class StubIdentityStore: DeviceIdentityStoring, @unchecked Sendable {
	private let fixedIdentity = LocalDeviceIdentity(
		userNameId: "USER_RECOVERY_TEST",
		displayAlias: "Test iPhone",
		fingerprintHex: String(repeating: "a", count: 64),
		publicKeyBytes: Data(repeating: 0x01, count: 32)
	)

	func loadOrCreateIdentity() -> LocalDeviceIdentity {
		return fixedIdentity
	}

	func updateDisplayAlias(_ updatedAlias: String) -> LocalDeviceIdentity {
		return fixedIdentity
	}

	func updateAvatarEmoji(_ updatedEmoji: String) -> LocalDeviceIdentity {
		return fixedIdentity
	}

	func regenerateIdentity() -> LocalDeviceIdentity {
		return fixedIdentity
	}
}

// -----------------------------------------------------------------------------
// 2. Helper & Classification Tests
// -----------------------------------------------------------------------------

private func waitBriefly() async throws {
	try await Task.sleep(for: .milliseconds(120))
}

final class NetworkInterfaceRecoveryTests: XCTestCase {
	private func makeTempDirectoryURL(label: String) throws -> URL {
		let directoryURL = FileManager.default.temporaryDirectory
			.appendingPathComponent(
				"AirShipRecoveryTest_\(label)_\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
		addTeardownBlock {
			try? FileManager.default.removeItem(at: directoryURL)
		}
		return directoryURL
	}

	private func makeLiveBridgeForTesting(
		advertiser: FakeBonjourPortAdvertiser,
		browser: FakePeerBrowser,
		pathMonitor: FakeNetworkPathMonitor,
		scheduler: RecordingRecoveryDelayScheduler,
		maxAttempts: Int = 5
	) throws -> RustAirShipCoreBridge {
		let policy = NetworkRecoveryPolicy(
			initialDelayNanoseconds: 1_000,
			maximumDelayNanoseconds: 8_000,
			maxConsecutiveAttempts: maxAttempts
		)
		return try RustAirShipCoreBridge(
			storageDirectoryURL: try makeTempDirectoryURL(label: "storage"),
			downloadsDirectoryURL: try makeTempDirectoryURL(label: "downloads"),
			defaultAlias: "Test iPhone",
			portAdvertiser: advertiser,
			browser: browser,
			pathMonitor: pathMonitor,
			recoveryDelayScheduler: scheduler,
			recoveryPolicy: policy,
			bindHost: "127.0.0.1"
		)
	}

	func testListenerAndBrowserErrorClassification() {
		let defunctError = NWError.dns(NetworkErrorCodeConstants.dnsDefunctConnection)
		let policyDeniedError = NWError.dns(NetworkErrorCodeConstants.dnsPolicyDenied)

		XCTAssertTrue(isDefunctConnectionError(defunctError))
		XCTAssertFalse(isDefunctConnectionError(policyDeniedError))
		XCTAssertTrue(isPolicyDeniedError(policyDeniedError))

		XCTAssertEqual(classifyListenerState(.ready), .active)
		XCTAssertEqual(classifyListenerState(.cancelled), .stopped)
		XCTAssertEqual(
			classifyListenerState(.failed(defunctError)),
			.failed(reason: defunctError.localizedDescription, isRecoverable: true)
		)
		XCTAssertEqual(
			classifyListenerState(.waiting(defunctError)),
			.failed(reason: defunctError.localizedDescription, isRecoverable: true)
		)
		XCTAssertEqual(
			classifyListenerState(.failed(policyDeniedError)),
			.failed(reason: "Local Network permission denied", isRecoverable: false)
		)
		XCTAssertEqual(
			classifyBrowserFailure(.failed(defunctError)),
			.failed(reason: defunctError.localizedDescription, isRecoverable: true)
		)
		XCTAssertEqual(
			classifyBrowserFailure(.waiting(defunctError)),
			.failed(reason: defunctError.localizedDescription, isRecoverable: true)
		)
		XCTAssertNil(classifyBrowserFailure(.ready))
	}

	func testRecoveryBackoffCalculationBounds() {
		let policy = NetworkRecoveryPolicy(
			initialDelayNanoseconds: 500_000_000,
			maximumDelayNanoseconds: 3_000_000_000,
			maxConsecutiveAttempts: 5
		)
		XCTAssertEqual(computeRecoveryBackoffNanoseconds(attempt: 1, policy: policy), 500_000_000)
		XCTAssertEqual(computeRecoveryBackoffNanoseconds(attempt: 2, policy: policy), 1_000_000_000)
		XCTAssertEqual(computeRecoveryBackoffNanoseconds(attempt: 3, policy: policy), 2_000_000_000)
		XCTAssertEqual(computeRecoveryBackoffNanoseconds(attempt: 4, policy: policy), 3_000_000_000)
		XCTAssertEqual(computeRecoveryBackoffNanoseconds(attempt: 30, policy: policy), 3_000_000_000)
	}

	// -------------------------------------------------------------------------
	// 3. Recovery Worker Behavior Tests
	// -------------------------------------------------------------------------

	func testRecoveryWorkerAutoRelaunchesAndResetsOnActive() async throws {
		let pathMonitor = FakeNetworkPathMonitor()
		let scheduler = RecordingRecoveryDelayScheduler()
		let recorder = AttemptRecorder()
		let worker = NetworkInterfaceRecoveryWorker(
			policy: NetworkRecoveryPolicy(
				initialDelayNanoseconds: 100,
				maximumDelayNanoseconds: 400,
				maxConsecutiveAttempts: 3
			),
			pathMonitor: pathMonitor,
			delayScheduler: scheduler
		)

		await worker.startMonitoring { attempt in
			await recorder.record(attempt: attempt)
			await worker.handleInterfaceStateChange(.active)
		}

		await worker.handleInterfaceStateChange(
			.failed(reason: "DefunctConnection", isRecoverable: true))
		try await waitBriefly()
		await worker.handleInterfaceStateChange(
			.failed(reason: "DefunctConnection", isRecoverable: true))
		try await waitBriefly()

		let attempts = await recorder.recordedAttempts()
		XCTAssertEqual(attempts, [1, 1])
	}

	func testRecoveryWorkerStopsAtMaxAttemptsAndResumesWhenPathReturns() async throws {
		let pathMonitor = FakeNetworkPathMonitor()
		let scheduler = RecordingRecoveryDelayScheduler()
		let recorder = AttemptRecorder()
		let worker = NetworkInterfaceRecoveryWorker(
			policy: NetworkRecoveryPolicy(
				initialDelayNanoseconds: 100,
				maximumDelayNanoseconds: 400,
				maxConsecutiveAttempts: 2
			),
			pathMonitor: pathMonitor,
			delayScheduler: scheduler
		)

		await worker.startMonitoring { attempt in
			await recorder.record(attempt: attempt)
			await worker.handleInterfaceStateChange(
				.failed(reason: "DefunctConnection", isRecoverable: true))
		}

		await worker.handleInterfaceStateChange(
			.failed(reason: "DefunctConnection", isRecoverable: true))
		try await waitBriefly()
		let attemptsBeforeRestore = await recorder.recordedAttempts()
		XCTAssertEqual(attemptsBeforeRestore, [1, 2])

		await pathMonitor.emit(.becameAvailable)
		try await waitBriefly()
		let attemptsAfterRestore = await recorder.recordedAttempts()
		XCTAssertEqual(attemptsAfterRestore, [1, 2, 1, 2])
	}

	func testRecoveryWorkerPausesDuringOutageAndIgnoresNonRecoverableError() async throws {
		let pathMonitor = FakeNetworkPathMonitor()
		let scheduler = RecordingRecoveryDelayScheduler()
		let recorder = AttemptRecorder()
		let worker = NetworkInterfaceRecoveryWorker(
			policy: NetworkRecoveryPolicy(
				initialDelayNanoseconds: 100,
				maximumDelayNanoseconds: 400,
				maxConsecutiveAttempts: 3
			),
			pathMonitor: pathMonitor,
			delayScheduler: scheduler
		)

		await worker.startMonitoring { attempt in
			await recorder.record(attempt: attempt)
			await worker.handleInterfaceStateChange(.active)
		}

		await worker.handleInterfaceStateChange(
			.failed(reason: "Local Network permission denied", isRecoverable: false)
		)
		try await waitBriefly()
		let afterDenied = await recorder.recordedAttempts()
		XCTAssertTrue(afterDenied.isEmpty)

		await pathMonitor.emit(.becameUnavailable)
		await worker.handleInterfaceStateChange(
			.failed(reason: "DefunctConnection", isRecoverable: true))
		try await waitBriefly()
		let whileOffline = await recorder.recordedAttempts()
		XCTAssertTrue(whileOffline.isEmpty)

		await pathMonitor.emit(.becameAvailable)
		try await waitBriefly()
		let afterOnline = await recorder.recordedAttempts()
		XCTAssertEqual(afterOnline, [1])
	}

	// -------------------------------------------------------------------------
	// 4. LiveBridge & SettingsViewModel Integration Tests
	// -------------------------------------------------------------------------

	func testLiveBridgeAutoRecoversFromAdvertiserAndBrowserDefunctErrors() async throws {
		let advertiser = FakeBonjourPortAdvertiser()
		let browser = FakePeerBrowser()
		let pathMonitor = FakeNetworkPathMonitor()
		let scheduler = RecordingRecoveryDelayScheduler()
		let bridge = try makeLiveBridgeForTesting(
			advertiser: advertiser,
			browser: browser,
			pathMonitor: pathMonitor,
			scheduler: scheduler
		)

		try await bridge.startBroadcasting()
		try await waitBriefly()
		XCTAssertEqual(
			bridge.getNetworkStatusDescription(), NetworkInterfaceState.active.statusDescription)
		let initialPort = await advertiser.lastAdvertisedPort
		XCTAssertNotNil(initialPort)
		XCTAssertGreaterThan(initialPort ?? 0, 0)

		let defunctState = NetworkInterfaceState.failed(
			reason: "DefunctConnection", isRecoverable: true)
		await advertiser.emitState(defunctState)
		try await waitBriefly()

		let advertiserStartsAfterListenerFailure = await advertiser.startCount
		let browserStartsAfterListenerFailure = await browser.startCount
		XCTAssertEqual(advertiserStartsAfterListenerFailure, 2)
		XCTAssertEqual(browserStartsAfterListenerFailure, 2)
		XCTAssertEqual(
			bridge.getNetworkStatusDescription(), NetworkInterfaceState.active.statusDescription)

		await browser.emitFailure(defunctState)
		try await waitBriefly()

		let advertiserStartsAfterBrowserFailure = await advertiser.startCount
		let browserStartsAfterBrowserFailure = await browser.startCount
		XCTAssertEqual(advertiserStartsAfterBrowserFailure, 3)
		XCTAssertEqual(browserStartsAfterBrowserFailure, 3)
		XCTAssertEqual(
			bridge.getNetworkStatusDescription(), NetworkInterfaceState.active.statusDescription)
		try await bridge.stopBroadcasting()
	}

	func testLiveBridgeForceRestartAndResumeFromFailedState() async throws {
		let advertiser = FakeBonjourPortAdvertiser()
		let browser = FakePeerBrowser()
		let pathMonitor = FakeNetworkPathMonitor()
		let scheduler = RecordingRecoveryDelayScheduler()
		let bridge = try makeLiveBridgeForTesting(
			advertiser: advertiser,
			browser: browser,
			pathMonitor: pathMonitor,
			scheduler: scheduler
		)

		try await bridge.startBroadcasting()
		try await bridge.restartNetworkInterface()
		try await waitBriefly()

		let startsAfterManualRestart = await advertiser.startCount
		XCTAssertEqual(startsAfterManualRestart, 2)

		await advertiser.emitState(
			.failed(reason: "Local Network permission denied", isRecoverable: false)
		)
		try await waitBriefly()
		XCTAssertTrue(bridge.getNetworkStatusDescription().contains("Listener Error:"))

		try await bridge.startBroadcasting()
		try await waitBriefly()
		let startsAfterResume = await advertiser.startCount
		XCTAssertEqual(startsAfterResume, 3)
		XCTAssertEqual(
			bridge.getNetworkStatusDescription(), NetworkInterfaceState.active.statusDescription)
		try await bridge.stopBroadcasting()
	}

	@MainActor
	func testSettingsViewModelLiveStatusAndForceReconnect() async throws {
		let bridge = MockCoreBridge()
		let viewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge
		)
		let observerTask = Task { await viewModel.startObservingNetworkStatus() }
		defer { observerTask.cancel() }

		try await waitBriefly()
		XCTAssertEqual(viewModel.networkInterfaceState, .active)

		let failedState = NetworkInterfaceState.failed(reason: "DefunctConnection", isRecoverable: true)
		bridge.emitNetworkStatus(failedState)
		try await waitBriefly()
		XCTAssertEqual(viewModel.networkInterfaceState, failedState)
		XCTAssertEqual(viewModel.networkStatusDescription, "Listener Error: DefunctConnection")

		await viewModel.performReconnectNetworkInterface()
		XCTAssertEqual(bridge.recordedRestartInterfaceCallCount(), 1)
		XCTAssertEqual(viewModel.networkInterfaceState, .active)
		XCTAssertEqual(viewModel.networkActionMessage, "Network interface restarted")
		XCTAssertFalse(viewModel.isReconnectingInterface)

		bridge.setSimulatedRestartError(CoreBridgeError.networkUnavailable)
		await viewModel.performReconnectNetworkInterface()
		XCTAssertEqual(
			viewModel.networkActionMessage, CoreBridgeError.networkUnavailable.errorDescription)
		XCTAssertFalse(viewModel.isReconnectingInterface)
	}
}
