import UniformTypeIdentifiers
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Test Doubles
// -----------------------------------------------------------------------------

private struct StubCameraAccessAuthorizer: CameraAccessAuthorizing {
	let result: CameraAuthorizationResult

	func requestCameraAccess() async -> CameraAuthorizationResult {
		return result
	}
}

// -----------------------------------------------------------------------------
// 2. ViewModel & Attachment Tests
// -----------------------------------------------------------------------------

@MainActor
final class AirShipViewModelTests: XCTestCase {
	private func makeMockBridge() -> MockCoreBridge {
		MockCoreBridge(
			localUserNameId: "TEST_USER_ID",
			localFingerprint: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
			initialPeers: [
				PeerBridgeModel(
					id: "USER_PEER_1",
					displayAlias: "Alice Phone",
					fingerprintHex: String(repeating: "1", count: 64),
					isTrusted: false
				)
			]
		)
	}

	private func makeTemporaryDirectory(prefix: String) throws -> URL {
		let directoryURL = FileManager.default.temporaryDirectory
			.appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
		addTeardownBlock {
			try? FileManager.default.removeItem(at: directoryURL)
		}
		return directoryURL
	}

	// -------------------------------------------------------------------------
	// Attachment Helpers
	// -------------------------------------------------------------------------

	func testAttachmentPureHelpers() {
		XCTAssertFalse(formattedByteSize(0).isEmpty)
		XCTAssertEqual(
			resolvedMimeType(forFileExtension: "pdf", fallbackContentType: nil),
			"application/pdf"
		)
		XCTAssertEqual(
			resolvedMimeType(forFileExtension: "unknown_ext_xyz", fallbackContentType: .png),
			"image/png"
		)
		XCTAssertEqual(
			resolvedMimeType(forFileExtension: "unknown_ext_xyz", fallbackContentType: nil),
			AttachmentMimeTypes.octetStream
		)
		XCTAssertEqual(
			resolvedTextAttachmentTitle(from: "\n   First Line Title   \nSecond line"),
			"First Line Title"
		)
		XCTAssertEqual(
			resolvedTextAttachmentTitle(from: "   \n  "),
			AttachmentConstants.defaultTextTitle
		)
		let longLine = String(repeating: "A", count: 55)
		XCTAssertEqual(resolvedTextAttachmentTitle(from: longLine).count, 41)

		let referenceDate = Date(timeIntervalSince1970: 1_700_000_000)
		XCTAssertEqual(
			generatedMediaFilename(prefix: "Camera", fileExtension: "jpg", timestamp: referenceDate),
			"Camera_20231114_221320.jpg"
		)
	}

	// -------------------------------------------------------------------------
	// Local Attachment Staging Service
	// -------------------------------------------------------------------------

	func testLocalStagingServiceCopiesAndCleansFiles() throws {
		let sourceDirectory = try makeTemporaryDirectory(prefix: "AirShipSource")
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipStaging")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)

		let pdfSourceURL = sourceDirectory.appendingPathComponent("Report.pdf")
		let pdfPayload = Data("PDF-TEST-PAYLOAD".utf8)
		try pdfPayload.write(to: pdfSourceURL)

		let stagedPdf = try stagingService.stageFileCopy(
			from: pdfSourceURL,
			sourceKind: .documentFile,
			fallbackContentType: nil
		)
		XCTAssertEqual(stagedPdf.name, "Report.pdf")
		XCTAssertEqual(stagedPdf.byteSize, Int64(pdfPayload.count))
		XCTAssertEqual(stagedPdf.mimeType, "application/pdf")
		XCTAssertEqual(stagedPdf.sourceKind, .documentFile)

		guard case .fileReference(let stagedURL) = stagedPdf.content else {
			XCTFail("Expected fileReference content for staged PDF")
			return
		}
		XCTAssertTrue(FileManager.default.fileExists(atPath: stagedURL.path))

		stagingService.removeStagedContent(for: stagedPdf)
		XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
		XCTAssertTrue(FileManager.default.fileExists(atPath: pdfSourceURL.path))
	}

	func testLocalStagingServiceStagesCameraMediaAndText() throws {
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipStaging")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)

		let jpegBytes = Data([0xFF, 0xD8, 0xFF, 0xE0])
		let stagedCamera = try stagingService.stageEncodedMedia(
			encodedBytes: jpegBytes,
			filename: "Camera_20261123_120000.jpg",
			mimeType: AttachmentMimeTypes.jpeg,
			sourceKind: .cameraCapture
		)
		XCTAssertEqual(stagedCamera.sourceKind, .cameraCapture)
		XCTAssertEqual(stagedCamera.byteSize, Int64(jpegBytes.count))
		XCTAssertEqual(stagedCamera.mimeType, AttachmentMimeTypes.jpeg)

		let stagedText = try stagingService.stageTextSnippet("Hello AirShip\nSecond line")
		XCTAssertEqual(stagedText.name, "Hello AirShip")
		XCTAssertEqual(stagedText.sourceKind, .textSnippet)
		XCTAssertEqual(stagedText.content, .textPayload("Hello AirShip\nSecond line"))
		XCTAssertEqual(stagedText.byteSize, Int64("Hello AirShip\nSecond line".utf8.count))

		XCTAssertThrowsError(try stagingService.stageTextSnippet("   \n\t ")) { thrownError in
			XCTAssertEqual(thrownError as? AttachmentStagingError, .emptyTextSnippet)
		}
	}

	// -------------------------------------------------------------------------
	// Send ViewModel: Empty -> Staged -> Sending -> Completed
	// -------------------------------------------------------------------------

	func testSendWorkflowTransitions() async {
		let bridge = makeMockBridge()
		let viewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge
		)
		XCTAssertEqual(viewModel.transferState, .empty)
		XCTAssertTrue(viewModel.stagedItems.isEmpty)

		viewModel.addPhotoAttachment(name: "Photo.png", size: 1024)
		XCTAssertEqual(viewModel.transferState, .staged)
		XCTAssertEqual(viewModel.stagedItems.count, 1)

		await viewModel.dispatchPackage(to: "USER_PEER_1")
		XCTAssertEqual(viewModel.transferState, .completed)

		viewModel.removeItem(id: viewModel.stagedItems[0].id)
		XCTAssertEqual(viewModel.transferState, .empty)
		XCTAssertTrue(viewModel.stagedItems.isEmpty)
	}

	// -------------------------------------------------------------------------
	// Send ViewModel: File Importer, Camera Capture & Text Sources
	// -------------------------------------------------------------------------

	func testSendViewModelFileImporterSuccessAndFailure() throws {
		let sourceDirectory = try makeTemporaryDirectory(prefix: "AirShipFiles")
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipFileStage")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)
		let bridge = makeMockBridge()
		let viewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagingService: stagingService,
			cameraAuthorizer: StubCameraAccessAuthorizer(result: .authorized)
		)

		let firstFileURL = sourceDirectory.appendingPathComponent("Notes.txt")
		let secondFileURL = sourceDirectory.appendingPathComponent("Image.png")
		try Data("Sample text".utf8).write(to: firstFileURL)
		try Data([0x89, 0x50, 0x4E, 0x47]).write(to: secondFileURL)

		viewModel.handleFileImporterResult(.success([firstFileURL, secondFileURL]))
		XCTAssertEqual(viewModel.stagedItems.count, 2)
		XCTAssertEqual(viewModel.transferState, .staged)
		XCTAssertNil(viewModel.attachmentErrorMessage)

		viewModel.handleFileImporterResult(
			.failure(NSError(domain: "AirShipTest", code: 42))
		)
		XCTAssertNotNil(viewModel.attachmentErrorMessage)
		XCTAssertEqual(viewModel.stagedItems.count, 2)

		viewModel.dismissAttachmentError()
		XCTAssertNil(viewModel.attachmentErrorMessage)

		for itemIdentifier in viewModel.stagedItems.map(\.id) {
			viewModel.removeItem(id: itemIdentifier)
		}
		XCTAssertEqual(viewModel.transferState, .empty)
		XCTAssertTrue(viewModel.stagedItems.isEmpty)
	}

	func testSendViewModelCameraAuthorizationAndCapture() async throws {
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipCamStage")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)

		let authorizedBridge = makeMockBridge()
		let authorizedViewModel = SendViewModel(
			peerDirectoryPort: authorizedBridge,
			packageSenderPort: authorizedBridge,
			networkTransportPort: authorizedBridge,
			stagingService: stagingService,
			cameraAuthorizer: StubCameraAccessAuthorizer(result: .authorized)
		)
		let canOpenCamera = await authorizedViewModel.prepareCameraCapture()
		XCTAssertTrue(canOpenCamera)
		XCTAssertNil(authorizedViewModel.attachmentErrorMessage)

		let sampleJpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
		authorizedViewModel.stageCapturedCameraImage(
			jpegBytes: sampleJpeg,
			capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
		)
		XCTAssertEqual(authorizedViewModel.stagedItems.count, 1)
		XCTAssertEqual(authorizedViewModel.stagedItems[0].sourceKind, .cameraCapture)
		XCTAssertEqual(authorizedViewModel.stagedItems[0].name, "Camera_20231114_221320.jpg")

		let deniedBridge = makeMockBridge()
		let deniedViewModel = SendViewModel(
			peerDirectoryPort: deniedBridge,
			packageSenderPort: deniedBridge,
			networkTransportPort: deniedBridge,
			stagingService: stagingService,
			cameraAuthorizer: StubCameraAccessAuthorizer(result: .denied)
		)
		let deniedResult = await deniedViewModel.prepareCameraCapture()
		XCTAssertFalse(deniedResult)
		XCTAssertEqual(
			deniedViewModel.attachmentErrorMessage,
			AttachmentStagingError.cameraPermissionDenied.errorDescription
		)
	}

	func testSendViewModelTextAttachmentValidation() throws {
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipTextStage")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)
		let bridge = makeMockBridge()
		let viewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagingService: stagingService
		)

		viewModel.addTextAttachment(textSnippet: "   ")
		XCTAssertTrue(viewModel.stagedItems.isEmpty)
		XCTAssertEqual(
			viewModel.attachmentErrorMessage,
			AttachmentStagingError.emptyTextSnippet.errorDescription
		)

		viewModel.dismissAttachmentError()
		viewModel.addTextAttachment(textSnippet: "Meeting Link\nhttps://example.com")
		XCTAssertEqual(viewModel.stagedItems.count, 1)
		XCTAssertEqual(viewModel.stagedItems[0].sourceKind, .textSnippet)
		XCTAssertEqual(
			viewModel.stagedItems[0].content,
			.textPayload("Meeting Link\nhttps://example.com")
		)
	}

	func testNearbyPeerSelectorViewModelDiscoveryDispatchAndCleanup() async throws {
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipDispatchStage")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)
		let bridge = makeMockBridge()
		let sendViewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagingService: stagingService
		)

		XCTAssertFalse(sendViewModel.canSendPackage)

		sendViewModel.stageCapturedCameraImage(jpegBytes: Data([0xFF, 0xD8, 0xFF, 0xD9]))
		sendViewModel.addTextAttachment(textSnippet: "Hello")
		XCTAssertTrue(sendViewModel.canSendPackage)

		guard case .fileReference(let stagedFileURL) = sendViewModel.stagedItems[0].content else {
			XCTFail("Expected fileReference for staged camera photo")
			return
		}
		XCTAssertTrue(FileManager.default.fileExists(atPath: stagedFileURL.path))

		let selectorViewModel = sendViewModel.makePeerSelectorViewModel()
		XCTAssertEqual(selectorViewModel.stagedItems.count, 2)
		XCTAssertEqual(selectorViewModel.totalStagedByteSize, 9)
		XCTAssertEqual(selectorViewModel.transferState, .ready)

		await selectorViewModel.loadNearbyPeers()
		XCTAssertEqual(selectorViewModel.nearbyPeers.count, 1)
		XCTAssertEqual(selectorViewModel.nearbyPeers[0].id, "USER_PEER_1")

		await selectorViewModel.dispatchPackage(to: "USER_PEER_1")
		XCTAssertEqual(selectorViewModel.selectedRecipientPeerId, "USER_PEER_1")
		XCTAssertEqual(selectorViewModel.transferState, .completed)

		selectorViewModel.finishCompletedTransfer()
		XCTAssertTrue(sendViewModel.stagedItems.isEmpty)
		XCTAssertEqual(sendViewModel.transferState, .empty)
		XCTAssertFalse(FileManager.default.fileExists(atPath: stagedFileURL.path))
	}

	func testNearbyPeerSelectorDisplayModeTransitionsAndRefresh() async throws {
		let bridge = makeMockBridge()
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipModeStage")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)
		let sendViewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagingService: stagingService
		)
		sendViewModel.addTextAttachment(textSnippet: "Radar Payload")

		let selectorViewModel = sendViewModel.makePeerSelectorViewModel()
		XCTAssertEqual(selectorViewModel.displayMode, .radar)

		selectorViewModel.showPeerList()
		XCTAssertEqual(selectorViewModel.displayMode, .list)

		selectorViewModel.showPeerRadar()
		XCTAssertEqual(selectorViewModel.displayMode, .radar)

		await selectorViewModel.refreshNearbyPeers()
		XCTAssertEqual(bridge.recordedRefreshDiscoveryCallCount(), 1)
		XCTAssertFalse(selectorViewModel.isDiscoveringPeers)
		XCTAssertEqual(selectorViewModel.nearbyPeers.count, 1)
		XCTAssertNil(selectorViewModel.errorMessage)
	}

	func testNearbyPeerSelectorRefreshFailureReportsError() async throws {
		let bridge = makeMockBridge()
		bridge.setSimulatedRefreshError(CoreBridgeError.networkUnavailable)
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipRefreshFail")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)
		let sendViewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagingService: stagingService
		)
		sendViewModel.addTextAttachment(textSnippet: "Radar Payload")

		let selectorViewModel = sendViewModel.makePeerSelectorViewModel()
		await selectorViewModel.refreshNearbyPeers()
		XCTAssertFalse(selectorViewModel.isDiscoveringPeers)
		XCTAssertEqual(
			selectorViewModel.errorMessage, CoreBridgeError.networkUnavailable.errorDescription)
	}

	// -------------------------------------------------------------------------
	// Receive ViewModel: Waiting -> Package Received -> Downloading
	// -------------------------------------------------------------------------

	func testReceiveWorkflowTransitions() {
		let bridge = makeMockBridge()
		let viewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge
		)
		XCTAssertEqual(viewModel.screenState, .waiting)

		let incomingItem = ReceivedPackageItem(
			id: "pkg_item_1",
			name: "Document.pdf",
			byteSize: 2048,
			isDownloaded: false
		)
		viewModel.simulateIncomingPackage(items: [incomingItem])
		XCTAssertEqual(viewModel.screenState, .packageReceived(items: [incomingItem]))

		viewModel.downloadSingleItem(id: "pkg_item_1")
		let expectedDownloaded = ReceivedPackageItem(
			id: "pkg_item_1",
			name: "Document.pdf",
			byteSize: 2048,
			isDownloaded: true
		)
		XCTAssertEqual(viewModel.screenState, .packageReceived(items: [expectedDownloaded]))

		viewModel.downloadAllItems()
		XCTAssertEqual(viewModel.screenState, .completed)
	}

	func testReceiveRadarOrbitalPositioning() {
		XCTAssertEqual(
			orbitalPeerOffset(atIndex: 0, totalCount: 0), OrbitalPeerOffset(horizontal: 0, vertical: 0))

		let singleOffset = orbitalPeerOffset(atIndex: 0, totalCount: 1, primaryRadius: 116)
		XCTAssertEqual(singleOffset.horizontal, 0, accuracy: 0.01)
		XCTAssertEqual(singleOffset.vertical, -116, accuracy: 0.01)

		let eastOffset = orbitalPeerOffset(atIndex: 1, totalCount: 4, primaryRadius: 116)
		XCTAssertEqual(eastOffset.horizontal, 116, accuracy: 0.01)
		XCTAssertEqual(eastOffset.vertical, 0, accuracy: 0.01)

		let overflowOffsets = (0..<8).map { peerIndex in
			orbitalPeerOffset(
				atIndex: peerIndex,
				totalCount: 8,
				primaryRadius: 116,
				secondaryRadius: 138,
				primaryRingCapacity: 6
			)
		}
		let firstRingDistance = hypot(overflowOffsets[0].horizontal, overflowOffsets[0].vertical)
		let secondRingDistance = hypot(overflowOffsets[6].horizontal, overflowOffsets[6].vertical)
		XCTAssertEqual(firstRingDistance, 116, accuracy: 0.01)
		XCTAssertEqual(secondRingDistance, 138, accuracy: 0.01)
		XCTAssertNotEqual(overflowOffsets[6], overflowOffsets[7])
	}

	func testReceiveRadarSonarPulsePhase() {
		XCTAssertEqual(sonarPulseProgress(elapsedSeconds: 1.0, cycleDuration: 0, waveOffset: 0), 0)
		XCTAssertEqual(
			sonarPulseProgress(elapsedSeconds: 0.0, cycleDuration: 2.0, waveOffset: 0.0), 0.0,
			accuracy: 0.001)
		XCTAssertEqual(
			sonarPulseProgress(elapsedSeconds: 1.0, cycleDuration: 2.0, waveOffset: 0.0), 0.5,
			accuracy: 0.001)
		XCTAssertEqual(
			sonarPulseProgress(elapsedSeconds: 1.0, cycleDuration: 2.0, waveOffset: 0.5), 0.0,
			accuracy: 0.001)

		let negativeElapsedPhase = sonarPulseProgress(
			elapsedSeconds: -0.5, cycleDuration: 2.0, waveOffset: 0.0)
		XCTAssertEqual(negativeElapsedPhase, 0.75, accuracy: 0.001)
	}

	func testReceiveRadarPeerDisplayLabelMasksUnresolvedPeerId() {
		let resolvedPeer = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "Alice Phone",
			fingerprintHex: "",
			isTrusted: false
		)
		XCTAssertEqual(radarPeerDisplayLabel(for: resolvedPeer), "Alice Phone")

		let exactMatchPeer = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "USER_A1B2C3D4",
			fingerprintHex: "",
			isTrusted: false
		)
		XCTAssertEqual(radarPeerDisplayLabel(for: exactMatchPeer), "Loading...")

		let caseInsensitiveMatchPeer = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "user_a1b2c3d4",
			fingerprintHex: "",
			isTrusted: false
		)
		XCTAssertEqual(radarPeerDisplayLabel(for: caseInsensitiveMatchPeer), "Loading...")

		let emptyAliasPeer = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "",
			fingerprintHex: "",
			isTrusted: false
		)
		XCTAssertEqual(radarPeerDisplayLabel(for: emptyAliasPeer), "Loading...")

		let whitespaceAliasPeer = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "   ",
			fingerprintHex: "",
			isTrusted: false
		)
		XCTAssertEqual(radarPeerDisplayLabel(for: whitespaceAliasPeer), "Loading...")

		let paddedAliasPeer = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "  Alice Phone  ",
			fingerprintHex: "",
			isTrusted: false
		)
		XCTAssertEqual(radarPeerDisplayLabel(for: paddedAliasPeer), "Alice Phone")

		XCTAssertEqual(resolvedPeerAvatarEmoji(nil), TransferProtocolConstants.defaultAvatarEmoji)
		XCTAssertEqual(resolvedPeerAvatarEmoji("   "), TransferProtocolConstants.defaultAvatarEmoji)
		XCTAssertEqual(resolvedPeerAvatarEmoji(" 🦊 "), "🦊")

		let peerWithDeviceName = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "Felix",
			fingerprintHex: "",
			isTrusted: false,
			deviceName: "  Felix's iPhone  "
		)
		XCTAssertEqual(radarPeerDeviceLabel(for: peerWithDeviceName), "Felix's iPhone")
		XCTAssertEqual(formattedPeerSubtitle(for: peerWithDeviceName), "Felix's iPhone · USER_A1B2C3D4")

		let peerWithDuplicateDeviceName = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "iPhone",
			fingerprintHex: "",
			isTrusted: false,
			deviceName: "iphone"
		)
		XCTAssertNil(radarPeerDeviceLabel(for: peerWithDuplicateDeviceName))

		let peerWithoutDeviceName = PeerBridgeModel(
			id: "USER_A1B2C3D4",
			displayAlias: "Felix",
			fingerprintHex: "",
			isTrusted: false,
			deviceName: ""
		)
		XCTAssertNil(radarPeerDeviceLabel(for: peerWithoutDeviceName))
		XCTAssertEqual(formattedPeerSubtitle(for: peerWithoutDeviceName), "USER_A1B2C3D4")
	}

	func testReceiveViewModelObservesNearbyPeersAndRefreshes() async throws {
		let bridge = makeMockBridge()
		let viewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge
		)
		let observerTask = Task { await viewModel.startObservingNearbyPeers() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(viewModel.nearbyPeers.count, 1)
		XCTAssertEqual(viewModel.nearbyPeers.first?.displayAlias, "Alice Phone")

		let updatedPeer = PeerBridgeModel(
			id: "USER_BOB",
			displayAlias: "Bob iPad",
			fingerprintHex: String(repeating: "2", count: 64),
			isTrusted: true
		)
		bridge.emitPeerSnapshot([updatedPeer])
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(viewModel.nearbyPeers, [updatedPeer])

		await viewModel.refreshNearbyPeers()
		XCTAssertEqual(bridge.recordedRefreshDiscoveryCallCount(), 1)
		XCTAssertFalse(viewModel.isRefreshingPeers)
		XCTAssertNil(viewModel.errorMessage)
	}

	func testReceiveViewModelRefreshFailureReportsError() async {
		let bridge = makeMockBridge()
		bridge.setSimulatedRefreshError(CoreBridgeError.networkUnavailable)
		let viewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge
		)

		await viewModel.refreshNearbyPeers()
		XCTAssertFalse(viewModel.isRefreshingPeers)
		XCTAssertEqual(viewModel.errorMessage, CoreBridgeError.networkUnavailable.errorDescription)
	}

	// -------------------------------------------------------------------------
	// Trust List ViewModel: Search, Heart Toggle & Removal
	// -------------------------------------------------------------------------

	func testTrustListPeerToggleAndFilter() async {
		let authenticatedProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(AuthenticatedAccount(uid: "test-uid", email: "test@example.com"))
		)
		let bridge = makeMockBridge()
		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authenticatedProvider
		)
		await viewModel.loadPeers()
		XCTAssertEqual(viewModel.peers.count, 1)
		XCTAssertFalse(viewModel.peers[0].isTrusted)

		await viewModel.toggleTrust(for: viewModel.peers[0])
		XCTAssertTrue(viewModel.peers[0].isTrusted)

		viewModel.searchQuery = "Alice"
		XCTAssertEqual(viewModel.filteredPeers.count, 1)

		viewModel.searchQuery = "NonExistent"
		XCTAssertEqual(viewModel.filteredPeers.count, 0)
	}

	func testTrustListSearchMatchesDeviceName() async throws {
		let authenticatedProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(AuthenticatedAccount(uid: "test-uid", email: "test@example.com"))
		)
		let bridge = MockCoreBridge()
		try await bridge.addPeer(
			identifier: "USER_FELIX_1",
			alias: "Felix",
			fingerprintHex: String(repeating: "1", count: 64),
			isTrusted: true,
			avatarEmoji: "🦊",
			deviceName: "Felix's MacBook Pro"
		)
		try await bridge.addPeer(
			identifier: "USER_FELIX_2",
			alias: "Felix",
			fingerprintHex: String(repeating: "2", count: 64),
			isTrusted: true,
			avatarEmoji: "🦊",
			deviceName: "Felix's iPhone"
		)

		let viewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authenticatedProvider
		)
		await viewModel.loadPeers()
		XCTAssertEqual(viewModel.filteredPeers.count, 2)

		viewModel.searchQuery = "MacBook"
		XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["USER_FELIX_1"])

		viewModel.searchQuery = "iPhone"
		XCTAssertEqual(viewModel.filteredPeers.map(\.id), ["USER_FELIX_2"])
	}

	func testAddingTrustedOfflinePeerExcludesItFromSendableAndReceiveRadarPeers() async throws {
		let connectedPeer = PeerBridgeModel(
			id: "USER_CONNECTED",
			displayAlias: "Connected Alice",
			fingerprintHex: String(repeating: "1", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(initialPeers: [connectedPeer])
		let authProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(AuthenticatedAccount(uid: "uid-1", email: "user@example.com"))
		)
		let trustViewModel = TrustListViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)
		let stagingDirectory = try makeTemporaryDirectory(prefix: "AirShipOfflinePeerStage")
		let stagingService = LocalAttachmentStagingService(stagingDirectoryURL: stagingDirectory)
		let sendViewModel = SendViewModel(
			peerDirectoryPort: bridge,
			packageSenderPort: bridge,
			networkTransportPort: bridge,
			stagingService: stagingService
		)
		sendViewModel.addTextAttachment(textSnippet: "Hello")
		let selectorViewModel = sendViewModel.makePeerSelectorViewModel()
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)

		let selectorObserver = Task { await selectorViewModel.startObservingNearbyPeers() }
		let receiveObserver = Task { await receiveViewModel.startObservingNearbyPeers() }
		defer {
			selectorObserver.cancel()
			receiveObserver.cancel()
		}

		await trustViewModel.loadPeers()
		trustViewModel.newUserIdInput = "USER_OFFLINE_TRUSTED"
		await trustViewModel.submitNewUser()

		XCTAssertEqual(
			trustViewModel.peers.map(\.id),
			["USER_CONNECTED", "USER_OFFLINE_TRUSTED"]
		)
		XCTAssertEqual(
			trustViewModel.peers.first(where: { $0.id == "USER_OFFLINE_TRUSTED" })?.isTrusted,
			true
		)

		await selectorViewModel.loadNearbyPeers()
		XCTAssertEqual(selectorViewModel.nearbyPeers.map(\.id), ["USER_CONNECTED"])

		await selectorViewModel.refreshNearbyPeers()
		XCTAssertEqual(selectorViewModel.nearbyPeers.map(\.id), ["USER_CONNECTED"])

		await receiveViewModel.refreshNearbyPeers()
		XCTAssertEqual(receiveViewModel.nearbyPeers.map(\.id), ["USER_CONNECTED"])
	}

	// -------------------------------------------------------------------------
	// Floating Bottom Bar: Horizontal Scrub Tab Resolution & Symbol Mapping
	// -------------------------------------------------------------------------

	func testNavigationTabIconMappings() {
		XCTAssertEqual(AirShipSymbol.blimpName, "airship")
		XCTAssertEqual(NavigationTab.transfer.icon, .customSymbol("airship"))
		XCTAssertEqual(NavigationTab.trustList.icon, .systemSymbol("person.2.fill"))
		XCTAssertEqual(NavigationTab.settings.icon, .systemSymbol("gearshape.fill"))
	}

	func testFloatingBottomBarTabResolution() {
		XCTAssertNil(resolvedNavigationTab(atHorizontalOffset: 50, totalBarWidth: 0))
		XCTAssertEqual(resolvedNavigationTab(atHorizontalOffset: -10, totalBarWidth: 300), .transfer)
		XCTAssertEqual(resolvedNavigationTab(atHorizontalOffset: 50, totalBarWidth: 300), .transfer)
		XCTAssertEqual(resolvedNavigationTab(atHorizontalOffset: 150, totalBarWidth: 300), .trustList)
		XCTAssertEqual(resolvedNavigationTab(atHorizontalOffset: 250, totalBarWidth: 300), .settings)
		XCTAssertEqual(resolvedNavigationTab(atHorizontalOffset: 400, totalBarWidth: 300), .settings)
	}

	// -------------------------------------------------------------------------
	// Home ViewModel: Default Receive Mode & Send/Receive Mode Switching
	// -------------------------------------------------------------------------

	func testHomeViewModelModeSwitchDefaultsToReceive() {
		let viewModel = HomeViewModel(identityPort: makeMockBridge())
		XCTAssertEqual(viewModel.selectedMode, .receive)

		viewModel.selectedMode = .send
		XCTAssertEqual(viewModel.selectedMode, .send)

		viewModel.selectedMode = .receive
		XCTAssertEqual(viewModel.selectedMode, .receive)
	}

	// -------------------------------------------------------------------------
	// Segmented Toggle: Horizontal Scrub Option Resolution
	// -------------------------------------------------------------------------

	func testSegmentedToggleOptionResolution() {
		XCTAssertNil(resolvedModeSwitchOption(atHorizontalOffset: 50, totalBarWidth: 0))
		XCTAssertEqual(resolvedModeSwitchOption(atHorizontalOffset: -10, totalBarWidth: 300), .send)
		XCTAssertEqual(resolvedModeSwitchOption(atHorizontalOffset: 75, totalBarWidth: 300), .send)
		XCTAssertEqual(resolvedModeSwitchOption(atHorizontalOffset: 225, totalBarWidth: 300), .receive)
		XCTAssertEqual(resolvedModeSwitchOption(atHorizontalOffset: 400, totalBarWidth: 300), .receive)
	}

	// -------------------------------------------------------------------------
	// PeerBridgeModel: Saved Flag & Own Device Annotation Preservation
	// -------------------------------------------------------------------------

	func testPeerIsSavedFlagTracksPersistedPeersAcrossMutations() async throws {
		let discoveredPeer = PeerBridgeModel(
			id: "USER_NEARBY_1",
			displayAlias: "Nearby Alice",
			fingerprintHex: String(repeating: "a", count: 64),
			isTrusted: false
		)
		let bridge = MockCoreBridge(initialPeers: [discoveredPeer])

		let initialPeers = try await bridge.listPeers()
		XCTAssertEqual(initialPeers.first?.isSaved, false)

		try await bridge.addPeer(
			identifier: "USER_OFFLINE_1",
			alias: "Offline Bob",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: true
		)
		try await bridge.setPeerTrust(peerIdentifier: "USER_NEARBY_1", isTrusted: true)

		let savedPeers = try await bridge.listPeers()
		XCTAssertEqual(savedPeers.first(where: { $0.id == "USER_NEARBY_1" })?.isSaved, true)
		XCTAssertEqual(savedPeers.first(where: { $0.id == "USER_OFFLINE_1" })?.isSaved, true)

		let annotated = annotatingOwnAccountDevices(savedPeers, ownDeviceIds: ["USER_NEARBY_1"])
		XCTAssertEqual(annotated.first(where: { $0.id == "USER_NEARBY_1" })?.isSaved, true)
		XCTAssertEqual(annotated.first(where: { $0.id == "USER_NEARBY_1" })?.isOwnAccountDevice, true)

		_ = try await bridge.removePeer(identifier: "USER_NEARBY_1")
		_ = try await bridge.removePeer(identifier: "USER_OFFLINE_1")

		let peersAfterRemoval = try await bridge.listPeers()
		XCTAssertEqual(peersAfterRemoval.map(\.id), ["USER_NEARBY_1"])
		XCTAssertEqual(peersAfterRemoval.first?.isSaved, false)
		XCTAssertEqual(peersAfterRemoval.first?.isTrusted, false)
	}
}
