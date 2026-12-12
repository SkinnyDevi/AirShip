import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

@MainActor
private final class SpyHapticFeedbackPlayer: HapticFeedbackPlaying {
	private(set) var packageReceivedPlayCount: Int = 0

	func playPackageReceivedFeedback() {
		packageReceivedPlayCount += 1
	}
}

@MainActor
final class ReceiveHapticFeedbackTests: XCTestCase {
	private func makeSamplePeer(
		id: String = "USER_TRUSTED",
		alias: String = "Alice Phone",
		fingerprintChar: String = "1",
		isTrusted: Bool
	) -> PeerBridgeModel {
		PeerBridgeModel(
			id: id,
			displayAlias: alias,
			fingerprintHex: String(repeating: fingerprintChar, count: 64),
			isTrusted: isTrusted
		)
	}

	private func makeSampleOffer(
		packageId: String = "pkg-1",
		senderId: String = "USER_TRUSTED",
		senderAlias: String = "Alice Phone",
		fingerprintChar: String = "1"
	) -> IncomingPackageOffer {
		IncomingPackageOffer(
			id: packageId,
			senderIdentifier: senderId,
			senderAlias: senderAlias,
			senderFingerprintHex: String(repeating: fingerprintChar, count: 64),
			items: [
				IncomingPackageItemBridgeModel(
					id: "item-1",
					name: "Photo.jpg",
					byteSize: 1024,
					mimeType: "image/jpeg",
					isTextSnippet: false,
					sha256Hex: String(repeating: "a", count: 64)
				)
			]
		)
	}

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

	func testIncomingOfferRequiringManualApprovalPlaysHapticFeedbackOnce() async throws {
		let untrustedPeer = makeSamplePeer(isTrusted: false)
		let bridge = MockCoreBridge(initialPeers: [untrustedPeer])
		let hapticSpy = SpyHapticFeedbackPlayer()
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			hapticFeedbackPlayer: hapticSpy
		)
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(100))
		bridge.emitIncomingOffer(makeSampleOffer())
		try await waitUntil {
			if case .packageReceived = receiveViewModel.screenState { return true }
			return false
		}

		guard case .packageReceived = receiveViewModel.screenState else {
			XCTFail("Expected .packageReceived state for manual acceptance")
			return
		}
		XCTAssertEqual(hapticSpy.packageReceivedPlayCount, 1)
	}

	func testTrustedAutoDownloadedOfferPlaysHapticFeedbackOnce() async throws {
		let trustedPeer = makeSamplePeer(isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [trustedPeer])
		bridge.setSimulatedDownloadResult(
			DownloadedItemResult(
				itemId: "item-1",
				savedFileURL: URL(fileURLWithPath: "/tmp/Photo.jpg"),
				textContent: nil
			)
		)
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let hapticSpy = SpyHapticFeedbackPlayer()
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider,
			hapticFeedbackPlayer: hapticSpy
		)
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(100))
		bridge.emitIncomingOffer(makeSampleOffer())
		try await waitUntil { receiveViewModel.screenState == .completed }

		XCTAssertEqual(receiveViewModel.screenState, .completed)
		XCTAssertEqual(hapticSpy.packageReceivedPlayCount, 1)
	}

	func testSenderCancellationDoesNotPlayExtraHapticFeedback() async throws {
		let bridge = MockCoreBridge()
		let hapticSpy = SpyHapticFeedbackPlayer()
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			hapticFeedbackPlayer: hapticSpy
		)
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(100))
		bridge.emitIncomingOffer(makeSampleOffer(packageId: "pkg-active"))
		try await waitUntil { hapticSpy.packageReceivedPlayCount == 1 }
		XCTAssertEqual(hapticSpy.packageReceivedPlayCount, 1)

		bridge.emitIncomingPackageCancellation(packageId: "pkg-active", senderAlias: "Alice Phone")
		try await waitUntil { receiveViewModel.screenState == .waiting }

		XCTAssertEqual(receiveViewModel.screenState, .waiting)
		XCTAssertEqual(hapticSpy.packageReceivedPlayCount, 1)
	}

	func testSystemHapticFeedbackPlayerCanPlayWithoutError() {
		let systemPlayer = SystemHapticFeedbackPlayer()
		systemPlayer.playPackageReceivedFeedback()
	}
}
