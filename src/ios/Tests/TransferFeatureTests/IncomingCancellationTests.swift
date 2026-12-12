import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport
@testable import AirShipLegacyNative

// -----------------------------------------------------------------------------
// 1. In-Memory Framed Channel & Close Event Test Doubles
// -----------------------------------------------------------------------------

private actor StubFramedByteChannel: FramedByteChannel {
	private var queuedIncomingFrames: [WireFrame] = []
	private var readWaiter: CheckedContinuation<WireFrame, Error>?
	private var terminalReadError: Error?
	private var writtenFrames: [WireFrame] = []
	private var isClosed = false

	func enqueueIncomingFrame(_ frame: WireFrame) {
		guard terminalReadError == nil, !isClosed else { return }
		if let waiter = readWaiter {
			readWaiter = nil
			waiter.resume(returning: frame)
			return
		}
		queuedIncomingFrames.append(frame)
	}

	func simulateRemoteDisconnect(
		error: Error = CoreBridgeError.transferFailed("Connection closed unexpectedly")
	) {
		guard terminalReadError == nil else { return }
		terminalReadError = error
		guard let waiter = readWaiter else { return }
		readWaiter = nil
		waiter.resume(throwing: error)
	}

	func readFrame() async throws -> WireFrame {
		if !queuedIncomingFrames.isEmpty {
			return queuedIncomingFrames.removeFirst()
		}
		if let terminalReadError {
			throw terminalReadError
		}
		if isClosed {
			throw CoreBridgeError.transferCancelled
		}
		return try await withCheckedThrowingContinuation { continuation in
			readWaiter = continuation
		}
	}

	func writeFrame(_ frame: WireFrame) async throws {
		guard !isClosed else { throw CoreBridgeError.transferCancelled }
		writtenFrames.append(frame)
	}

	func close() async {
		isClosed = true
		if let waiter = readWaiter {
			readWaiter = nil
			waiter.resume(throwing: CoreBridgeError.transferCancelled)
		}
	}

	func recordedWrittenFrames() -> [WireFrame] {
		writtenFrames
	}
}

private actor IncomingCloseEventRecorder {
	typealias RecordedEvent = (
		packageId: String,
		senderAlias: String,
		reason: IncomingSessionCloseReason
	)

	private var events: [RecordedEvent] = []
	private var waiter: CheckedContinuation<RecordedEvent, Never>?

	func record(packageId: String, senderAlias: String, reason: IncomingSessionCloseReason) {
		if let pendingWaiter = waiter {
			waiter = nil
			pendingWaiter.resume(returning: (packageId, senderAlias, reason))
			return
		}
		events.append((packageId, senderAlias, reason))
	}

	func nextEvent() async -> RecordedEvent {
		if !events.isEmpty {
			return events.removeFirst()
		}
		return await withCheckedContinuation { continuation in
			waiter = continuation
		}
	}
}

// -----------------------------------------------------------------------------
// 2. Test Fixture Builders
// -----------------------------------------------------------------------------

private func makeSampleManifest(
	packageId: String = "pkg-cancel-1",
	senderAlias: String = "Alice Phone"
) -> WirePackageManifest {
	WirePackageManifest(
		packageId: packageId,
		senderId: "USER_ALICE",
		senderAlias: senderAlias,
		senderFingerprint: String(repeating: "a", count: 64),
		items: [
			WireManifestItem(
				id: "item-1",
				name: "photo.jpg",
				byteSize: 1024,
				mimeType: "image/jpeg",
				isTextSnippet: false,
				sha256Hex: String(repeating: "b", count: 64)
			)
		]
	)
}

private func makeSampleOffer(
	packageId: String = "pkg-offer-1",
	senderAlias: String = "Alice Phone"
) -> IncomingPackageOffer {
	IncomingPackageOffer(
		id: packageId,
		senderIdentifier: "USER_ALICE",
		senderAlias: senderAlias,
		senderFingerprintHex: String(repeating: "a", count: 64),
		items: [
			IncomingPackageItemBridgeModel(
				id: "item-1",
				name: "note.txt",
				byteSize: 12,
				mimeType: "text/plain",
				isTextSnippet: true,
				sha256Hex: String(repeating: "c", count: 64)
			)
		]
	)
}

// -----------------------------------------------------------------------------
// 3. IncomingPackageSession Cancellation Tests
// -----------------------------------------------------------------------------

final class IncomingSessionCancellationTests: XCTestCase {
	private func openStubSession(
		packageId: String = "pkg-cancel-1",
		senderAlias: String = "Alice Phone"
	) async throws -> (StubFramedByteChannel, IncomingPackageSession, IncomingCloseEventRecorder) {
		let channel = StubFramedByteChannel()
		let recorder = IncomingCloseEventRecorder()
		let manifest = makeSampleManifest(packageId: packageId, senderAlias: senderAlias)
		let offerFrame = try WireTransferHandler.encodeWireFrame(type: .manifestOffer, payload: manifest)
		await channel.enqueueIncomingFrame(offerFrame)

		let tempDir = FileManager.default.temporaryDirectory
			.appendingPathComponent("AirShipCancelTest_\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
		addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }

		let (session, _) = try await IncomingPackageSession.open(
			channel: channel,
			downloadsDirectoryURL: tempDir,
			onClosed: { closedPackageId, closedSenderAlias, reason in
				Task {
					await recorder.record(
						packageId: closedPackageId,
						senderAlias: closedSenderAlias,
						reason: reason
					)
				}
			}
		)
		return (channel, session, recorder)
	}

	func testSenderCancellationFrameWhileIdleNotifiesSessionClosed() async throws {
		let (channel, session, recorder) = try await openStubSession()
		_ = session

		let cancelFrame = try WireTransferHandler.encodeWireFrame(
			type: .transferError,
			payload: WireErrorPayload(message: TransferCancellationConstants.wireCancelledBySenderMessage)
		)
		await channel.enqueueIncomingFrame(cancelFrame)

		let closeEvent = await recorder.nextEvent()
		XCTAssertEqual(closeEvent.packageId, "pkg-cancel-1")
		XCTAssertEqual(closeEvent.senderAlias, "Alice Phone")
		XCTAssertEqual(closeEvent.reason, .cancelledBySender)
	}

	func testSenderAbruptDisconnectWhileIdleNotifiesSessionClosed() async throws {
		let (channel, session, recorder) = try await openStubSession()
		_ = session

		await channel.simulateRemoteDisconnect()

		let closeEvent = await recorder.nextEvent()
		XCTAssertEqual(closeEvent.packageId, "pkg-cancel-1")
		XCTAssertEqual(closeEvent.reason, .cancelledBySender)
	}

	func testSenderCancellationMidDownloadThrowsCancelledAndNotifiesClosed() async throws {
		let (channel, session, recorder) = try await openStubSession()
		let downloadTask = Task {
			try await session.downloadItems(itemIds: ["item-1"]) { _ in }
		}
		try await Task.sleep(for: .milliseconds(80))

		let cancelFrame = try WireTransferHandler.encodeWireFrame(
			type: .transferError,
			payload: WireErrorPayload(message: TransferCancellationConstants.wireCancelledBySenderMessage)
		)
		await channel.enqueueIncomingFrame(cancelFrame)

		do {
			_ = try await downloadTask.value
			XCTFail("Expected CoreBridgeError.transferCancelled")
		} catch let bridgeError as CoreBridgeError {
			XCTAssertEqual(bridgeError, .transferCancelled)
		}

		let closeEvent = await recorder.nextEvent()
		XCTAssertEqual(closeEvent.reason, .cancelledBySender)
	}

	func testReceiverDeclineNotifiesRejectedInsteadOfSenderCancelled() async throws {
		let (_, session, recorder) = try await openStubSession()

		await session.rejectSession(reason: "Declined by recipient")

		let closeEvent = await recorder.nextEvent()
		XCTAssertEqual(closeEvent.packageId, "pkg-cancel-1")
		XCTAssertEqual(closeEvent.reason, .rejectedByReceiver)
	}
}

// -----------------------------------------------------------------------------
// 4. ReceiveViewModel Cancellation State & Alert Tests
// -----------------------------------------------------------------------------

@MainActor
final class ReceiveViewModelCancellationTests: XCTestCase {
	private func waitUntil(
		timeout: Duration = .seconds(1),
		condition: () -> Bool
	) async throws {
		let deadline = ContinuousClock.now + timeout
		while !condition() {
			if ContinuousClock.now >= deadline {
				return
			}
			try await Task.sleep(for: .milliseconds(10))
		}
	}

	func testSenderCancelOnPackageListReturnsToWaitingWithAlert() async throws {
		let bridge = MockCoreBridge()
		let viewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge
		)
		let listenerTask = Task { await viewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(100))
		bridge.emitIncomingOffer(makeSampleOffer(packageId: "pkg-active"))
		try await waitUntil {
			if case .packageReceived = viewModel.screenState { return true }
			return false
		}

		guard case .packageReceived = viewModel.screenState else {
			XCTFail("Expected packageReceived state")
			return
		}

		bridge.emitIncomingPackageCancellation(packageId: "pkg-active", senderAlias: "Alice Phone")
		try await waitUntil { viewModel.screenState == .waiting }

		XCTAssertEqual(viewModel.screenState, .waiting)
		XCTAssertNil(viewModel.senderAlias)
		XCTAssertNil(viewModel.errorMessage)
		XCTAssertEqual(
			viewModel.cancellationAlertMessage,
			TransferCancellationConstants.receiverCancelledBySenderAlert
		)

		viewModel.dismissCancellationAlert()
		XCTAssertNil(viewModel.cancellationAlertMessage)
	}

	func testSenderCancelDuringDownloadReturnsToWaitingWithAlert() async throws {
		let bridge = MockCoreBridge()
		bridge.setSimulatedDownloadError(CoreBridgeError.transferCancelled)
		let viewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge
		)
		let listenerTask = Task { await viewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(100))
		bridge.emitIncomingOffer(makeSampleOffer(packageId: "pkg-downloading"))
		try await waitUntil {
			if case .packageReceived = viewModel.screenState { return true }
			return false
		}

		await viewModel.performDownloadAllItems()

		XCTAssertEqual(viewModel.screenState, .waiting)
		XCTAssertNil(viewModel.errorMessage)
		XCTAssertEqual(
			viewModel.cancellationAlertMessage,
			TransferCancellationConstants.receiverCancelledBySenderAlert
		)
	}

	func testMismatchedOrCompletedPackageCancellationIsIgnored() async throws {
		let bridge = MockCoreBridge()
		let viewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge
		)
		let listenerTask = Task { await viewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(100))
		bridge.emitIncomingOffer(makeSampleOffer(packageId: "pkg-current"))
		try await waitUntil {
			if case .packageReceived = viewModel.screenState { return true }
			return false
		}

		bridge.emitIncomingPackageCancellation(packageId: "pkg-stale")
		try await Task.sleep(for: .milliseconds(60))

		guard case .packageReceived = viewModel.screenState else {
			XCTFail("Expected stale cancellation to leave active offer intact")
			return
		}
		XCTAssertNil(viewModel.cancellationAlertMessage)

		await viewModel.performDownloadAllItems()
		XCTAssertEqual(viewModel.screenState, .completed)

		bridge.emitIncomingPackageCancellation(packageId: "pkg-current")
		try await Task.sleep(for: .milliseconds(60))

		XCTAssertEqual(viewModel.screenState, .completed)
		XCTAssertNil(viewModel.cancellationAlertMessage)
	}
}

// -----------------------------------------------------------------------------
// 5. Sender Cancellation ViewModel Tests
// -----------------------------------------------------------------------------

@MainActor
final class SenderCancellationViewModelTests: XCTestCase {
	private func makeStagedItem() -> StagedItem {
		StagedItem(
			id: "staged-1",
			name: "note.txt",
			byteSize: 5,
			mimeType: "text/plain",
			systemIconName: "doc.text",
			sourceKind: .textSnippet,
			content: .textPayload("Hello")
		)
	}

	func testDispatchCancelledErrorResetsSilentlyToReadyWithoutAlert() async {
		let bridge = MockCoreBridge()
		bridge.setSimulatedSendError(CoreBridgeError.transferCancelled)
		let selectorViewModel = NearbyPeerSelectorViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagedItems: [makeStagedItem()]
		)

		await selectorViewModel.dispatchPackage(to: "USER_BOB")

		XCTAssertEqual(selectorViewModel.transferState, .ready)
		XCTAssertNil(selectorViewModel.selectedRecipientPeerId)
		XCTAssertNil(selectorViewModel.transferProgressFraction)
		XCTAssertNil(selectorViewModel.errorMessage)
	}

	func testCancelActiveTransferSuppressesConnectionClosedErrorAlert() async throws {
		let bridge = MockCoreBridge()
		bridge.setSimulatedSendDelay(.milliseconds(300))
		bridge.setSimulatedSendError(CoreBridgeError.transferFailed("Connection closed unexpectedly"))
		let selectorViewModel = NearbyPeerSelectorViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagedItems: [makeStagedItem()]
		)

		let dispatchTask = Task {
			await selectorViewModel.dispatchPackage(to: "USER_BOB")
		}
		try await Task.sleep(for: .milliseconds(50))
		await selectorViewModel.cancelActiveTransfer()
		await dispatchTask.value

		XCTAssertTrue(bridge.wasOutgoingTransferCancelled())
		XCTAssertEqual(selectorViewModel.transferState, .ready)
		XCTAssertNil(selectorViewModel.selectedRecipientPeerId)
		XCTAssertNil(selectorViewModel.transferProgressFraction)
		XCTAssertNil(selectorViewModel.errorMessage)
	}
}
