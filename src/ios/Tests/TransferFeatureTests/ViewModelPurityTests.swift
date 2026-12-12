import Foundation
import UniformTypeIdentifiers
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

@MainActor
final class ViewModelPurityTests: XCTestCase {
	func testSendViewModelStagesPureAttachmentInputsAndCleansUpTemporaryDirectory() async throws {
		let tempParent = FileManager.default.temporaryDirectory
			.appendingPathComponent("airship-purity-test-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: tempParent, withIntermediateDirectories: true)
		let sourceFileURL = tempParent.appendingPathComponent("sample.jpg")
		try Data("fake-jpeg-bytes".utf8).write(to: sourceFileURL)

		let peerPort = FakePeerDirectoryPort()
		let senderPort = FakePackageSenderPort()
		let networkPort = FakeNetworkTransportPort()
		let sendViewModel = SendViewModel(
			peerDirectoryPort: peerPort,
			packageSenderPort: senderPort,
			networkTransportPort: networkPort
		)
		defer { sendViewModel.clearStagedItems() }

		let input = StagedAttachmentInput(
			temporaryFileURL: sourceFileURL,
			sourceKind: .photoLibrary,
			fallbackContentType: .jpeg,
			cleanupParentDirectory: true
		)

		sendViewModel.stageAttachmentInputs([.success(input)])

		XCTAssertEqual(sendViewModel.stagedItems.count, 1)
		XCTAssertEqual(sendViewModel.stagedItems.first?.sourceKind, .photoLibrary)
		XCTAssertEqual(sendViewModel.transferState, .staged)
		XCTAssertNil(sendViewModel.attachmentErrorMessage)
		XCTAssertFalse(FileManager.default.fileExists(atPath: tempParent.path))
	}

	func testSendViewModelReportsAttachmentInputFailuresWithoutCrashing() {
		let sendViewModel = SendViewModel(
			peerDirectoryPort: FakePeerDirectoryPort(),
			packageSenderPort: FakePackageSenderPort(),
			networkTransportPort: FakeNetworkTransportPort()
		)

		sendViewModel.stageAttachmentInputs([
			.failure(AttachmentStagingError.photoLoadFailed("Unsupported media item"))
		])

		XCTAssertTrue(sendViewModel.stagedItems.isEmpty)
		XCTAssertEqual(
			sendViewModel.attachmentErrorMessage,
			AttachmentStagingError.photoLoadFailed("Unsupported media item").errorDescription
		)
	}
}
