import Foundation
import Network
import Synchronization
import XCTest

@testable import AirShipDomain
@testable import AirShipCoreBridge
@testable import FeatureTransfer
@testable import FeatureSettings
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Minimal Test Doubles for RustCore Collaborators
// -----------------------------------------------------------------------------

private final class StubRustCoreController: RustCoreControlling, Sendable {
	private struct State {
		var identity: LocalDeviceIdentity
		var peers: [PeerBridgeModel] = []
		var sentPackages: [(host: String, port: UInt16, items: [OutgoingTransferItem])] = []
		var cancelCount = 0
		var downloadedCalls: [(packageId: String, itemIds: [String])] = []
		var finishedPackageIds: [String] = []
		var rejectedPackages: [(packageId: String, reason: String)] = []
	}

	private let state: Mutex<State>

	init(
		identity: LocalDeviceIdentity = LocalDeviceIdentity(
			userNameId: "USER_STUB_LOCAL",
			displayAlias: "Stub Mac",
			fingerprintHex: String(repeating: "a", count: 64),
			publicKeyBytes: Data(repeating: 0x11, count: 32),
			avatarEmoji: "🚀",
			deviceName: "Stub MacBook"
		),
		initialPeers: [PeerBridgeModel] = []
	) {
		self.state = Mutex(State(identity: identity, peers: initialPeers))
	}

	func getLocalIdentity() throws -> LocalDeviceIdentity {
		state.withLock { $0.identity }
	}

	func updateLocalAlias(_ updatedAlias: String) throws -> LocalDeviceIdentity {
		state.withLock { current in
			current.identity = LocalDeviceIdentity(
				userNameId: current.identity.userNameId,
				displayAlias: updatedAlias,
				fingerprintHex: current.identity.fingerprintHex,
				publicKeyBytes: current.identity.publicKeyBytes,
				avatarEmoji: current.identity.avatarEmoji,
				deviceName: current.identity.deviceName
			)
			return current.identity
		}
	}

	func updateLocalAvatarEmoji(_ updatedEmoji: String) throws -> LocalDeviceIdentity {
		state.withLock { current in
			current.identity = LocalDeviceIdentity(
				userNameId: current.identity.userNameId,
				displayAlias: current.identity.displayAlias,
				fingerprintHex: current.identity.fingerprintHex,
				publicKeyBytes: current.identity.publicKeyBytes,
				avatarEmoji: updatedEmoji,
				deviceName: current.identity.deviceName
			)
			return current.identity
		}
	}

	func updateLocalDeviceName(_ updatedDeviceName: String) throws -> LocalDeviceIdentity {
		state.withLock { current in
			current.identity = LocalDeviceIdentity(
				userNameId: current.identity.userNameId,
				displayAlias: current.identity.displayAlias,
				fingerprintHex: current.identity.fingerprintHex,
				publicKeyBytes: current.identity.publicKeyBytes,
				avatarEmoji: current.identity.avatarEmoji,
				deviceName: updatedDeviceName
			)
			return current.identity
		}
	}

	func resetLocalIdentity(defaultAlias: String) throws -> LocalDeviceIdentity {
		state.withLock { current in
			current.identity = LocalDeviceIdentity(
				userNameId: "USER_RESET_NEW",
				displayAlias: defaultAlias,
				fingerprintHex: String(repeating: "f", count: 64),
				publicKeyBytes: Data(repeating: 0x22, count: 32),
				avatarEmoji: current.identity.avatarEmoji,
				deviceName: current.identity.deviceName
			)
			return current.identity
		}
	}

	func startListening(
		bindHost: String,
		port: UInt16,
		onEvent: @escaping @Sendable (IncomingPackageEvent) -> Void
	) throws -> UInt16 {
		return 53317
	}

	func stopListening() throws {}

	func listAllPeers() throws -> [PeerBridgeModel] {
		state.withLock { $0.peers }
	}

	func addPeer(
		identifier: String,
		alias: String,
		fingerprintHex: String,
		isTrusted: Bool,
		avatarEmoji: String,
		deviceName: String
	) throws {
		state.withLock { current in
			current.peers.removeAll { $0.id == identifier }
			current.peers.append(
				PeerBridgeModel(
					id: identifier,
					displayAlias: alias,
					fingerprintHex: fingerprintHex,
					isTrusted: isTrusted,
					avatarEmoji: avatarEmoji,
					deviceName: deviceName,
					isSaved: true
				)
			)
		}
	}

	func setPeerTrustStatus(peerIdentifier: String, isTrusted: Bool) throws {
		try state.withLock { current in
			guard let idx = current.peers.firstIndex(where: { $0.id == peerIdentifier }) else {
				throw CoreBridgeError.peerNotFound(peerIdentifier)
			}
			let existing = current.peers[idx]
			current.peers[idx] = PeerBridgeModel(
				id: existing.id,
				displayAlias: existing.displayAlias,
				fingerprintHex: existing.fingerprintHex,
				isTrusted: isTrusted,
				avatarEmoji: existing.avatarEmoji,
				deviceName: existing.deviceName,
				isSaved: true
			)
		}
	}

	func removePeer(identifier: String) throws -> Bool {
		state.withLock { current in
			let before = current.peers.count
			current.peers.removeAll { $0.id == identifier }
			return current.peers.count < before
		}
	}

	func sendPackage(
		host: String,
		port: UInt16,
		items: [OutgoingTransferItem],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws {
		state.withLock { $0.sentPackages.append((host, port, items)) }
		onProgress(TransferProgressUpdate(phase: .completed))
	}

	func cancelOutgoingTransfer() {
		state.withLock { $0.cancelCount += 1 }
	}

	func downloadIncomingItems(
		packageId: String,
		itemIds: [String],
		onProgress: @escaping @Sendable (TransferProgressUpdate) -> Void
	) throws -> [DownloadedItemResult] {
		state.withLock { $0.downloadedCalls.append((packageId, itemIds)) }
		onProgress(TransferProgressUpdate(phase: .completed))
		return itemIds.map { DownloadedItemResult(itemId: $0, savedFileURL: nil, textContent: "ok") }
	}

	func finishIncomingPackage(packageId: String) throws {
		state.withLock { $0.finishedPackageIds.append(packageId) }
	}

	func rejectIncomingPackage(packageId: String, reason: String) throws {
		state.withLock { $0.rejectedPackages.append((packageId, reason)) }
	}

	func recordedSentPackages() -> [(host: String, port: UInt16, items: [OutgoingTransferItem])] {
		state.withLock { $0.sentPackages }
	}

	func recordedCancelCount() -> Int {
		state.withLock { $0.cancelCount }
	}

	func recordedFinishedPackageIds() -> [String] {
		state.withLock { $0.finishedPackageIds }
	}

	func recordedRejectedPackages() -> [(packageId: String, reason: String)] {
		state.withLock { $0.rejectedPackages }
	}
}

private actor StubPeerBrowser: PeerBrowserProtocol {
	private var records: [DiscoveredPeerRecord] = []
	private var onPeersChanged: (@Sendable ([DiscoveredPeerRecord]) -> Void)?

	func startBrowsing(
		localUserNameId: String,
		onPeersChanged: @escaping @Sendable ([DiscoveredPeerRecord]) -> Void,
		onFailure: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async {
		self.onPeersChanged = onPeersChanged
		onPeersChanged(records)
	}

	func stopBrowsing() async {
		onPeersChanged = nil
	}

	func currentDiscoveredPeers() async -> [DiscoveredPeerRecord] {
		records
	}

	func endpoint(forPeerId peerId: String) async -> NWEndpoint? {
		records.first(where: { $0.peerModel.id == peerId })?.endpoint
	}

	func emit(_ updatedRecords: [DiscoveredPeerRecord]) {
		records = updatedRecords
		onPeersChanged?(updatedRecords)
	}
}

private struct StubEndpointResolver: PeerEndpointResolving {
	let resolved: ResolvedPeerEndpoint

	func resolve(endpoint: NWEndpoint) async throws -> ResolvedPeerEndpoint {
		resolved
	}
}

private actor SpyBackgroundAssertion: BackgroundTaskAsserting {
	private(set) var beganNames: [String] = []
	private(set) var endedTokens: [BackgroundTaskToken] = []

	func begin(name: String) async -> BackgroundTaskToken {
		beganNames.append(name)
		return BackgroundTaskToken(rawIdentifier: beganNames.count)
	}

	func end(_ token: BackgroundTaskToken) async {
		endedTokens.append(token)
	}
}

// -----------------------------------------------------------------------------
// 2. PeerDirectorySynchronizer & TransferSessionCoordinator Tests
// -----------------------------------------------------------------------------

final class RustCoreCollaboratorsTests: XCTestCase {
	func testPeerDirectorySynchronizerMergesAndReconcilesPlaceholderFingerprint() async throws {
		let placeholderPeer = PeerBridgeModel(
			id: "USER_BOB",
			displayAlias: "USER_BOB",
			fingerprintHex: String(repeating: "0", count: 64),
			isTrusted: true,
			isSaved: true
		)
		let rustCore = StubRustCoreController(initialPeers: [placeholderPeer])
		let browser = StubPeerBrowser()
		let queue = DispatchQueue(label: "test.peer.sync")
		let synchronizer = PeerDirectorySynchronizer(
			rustCore: rustCore,
			browser: browser,
			ffiQueue: queue
		)

		await synchronizer.startBrowsing(
			localUserNameId: "USER_STUB_LOCAL",
			generation: 1,
			onFailure: { _ in }
		)

		let realFingerprint = String(repeating: "9", count: 64)
		let discovered = DiscoveredPeerRecord(
			peerModel: PeerBridgeModel(
				id: "USER_BOB",
				displayAlias: "Bob iPhone",
				fingerprintHex: realFingerprint,
				isTrusted: false,
				avatarEmoji: "🦊",
				deviceName: "Bob's iPhone"
			),
			endpoint: .hostPort(host: "127.0.0.1", port: 53317)
		)
		await browser.emit([discovered])
		let deadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < deadline {
			let current = try await synchronizer.currentPeerSnapshot()
			if current.first(where: { $0.id == "USER_BOB" })?.fingerprintHex == realFingerprint {
				break
			}
			try await Task.sleep(for: .milliseconds(10))
		}

		let allPeers = try await synchronizer.currentPeerSnapshot()
		let bob = try XCTUnwrap(allPeers.first(where: { $0.id == "USER_BOB" }))
		XCTAssertEqual(bob.displayAlias, "Bob iPhone")
		XCTAssertEqual(bob.fingerprintHex, realFingerprint)
		XCTAssertEqual(bob.deviceName, "Bob's iPhone")
		XCTAssertTrue(bob.isTrusted)
		XCTAssertTrue(bob.isSaved)

		try await synchronizer.revokeCloudTrustSession()
		let afterRevoke = try await synchronizer.currentPeerSnapshot()
		XCTAssertEqual(afterRevoke.first(where: { $0.id == "USER_BOB" })?.isTrusted, false)
	}

	func testTransferSessionCoordinatorAssertsBackgroundTasksAndDelegatesFfi() async throws {
		let rustCore = StubRustCoreController()
		let resolver = StubEndpointResolver(
			resolved: ResolvedPeerEndpoint(host: "127.0.0.1", port: 53317)
		)
		let assertion = SpyBackgroundAssertion()
		let queue = DispatchQueue(label: "test.transfer.session")
		let coordinator = TransferSessionCoordinator(
			rustCore: rustCore,
			endpointResolver: resolver,
			backgroundAssertion: assertion,
			ffiQueue: queue
		)

		let outgoing = OutgoingTransferItem(
			id: "item-1",
			name: "hello.txt",
			byteSize: 5,
			mimeType: "text/plain",
			isTextSnippet: true,
			payloadSource: .textContent("hello")
		)
		try await coordinator.sendPackage(
			endpoint: .hostPort(host: "127.0.0.1", port: 53317),
			items: [outgoing],
			onProgress: { _ in }
		)
		XCTAssertEqual(rustCore.recordedSentPackages().count, 1)

		let downloaded = try await coordinator.downloadItems(
			packageId: "pkg-1",
			itemIds: ["item-1"],
			onProgress: { _ in }
		)
		XCTAssertEqual(downloaded.map(\.itemId), ["item-1"])

		await coordinator.cancelOutgoingTransfer()
		await coordinator.finishPackage(packageId: "pkg-1")
		await coordinator.rejectPackage(packageId: "pkg-2", reason: "Declined")
		let assertionDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < assertionDeadline {
			let endedCount = await assertion.endedTokens.count
			if endedCount >= 2 { break }
			try await Task.sleep(for: .milliseconds(10))
		}

		let began = await assertion.beganNames
		let ended = await assertion.endedTokens
		XCTAssertEqual(began, ["AirShipOutgoingTransfer", "AirShipIncomingTransfer"])
		XCTAssertEqual(ended.count, 2)
		XCTAssertEqual(rustCore.recordedCancelCount(), 1)
		XCTAssertEqual(rustCore.recordedFinishedPackageIds(), ["pkg-1"])
		XCTAssertEqual(rustCore.recordedRejectedPackages().first?.packageId, "pkg-2")
	}

	func testRustAirShipCoreFacadePublishesLiveIdentityStreamUpdates() async throws {
		let rustCore = StubRustCoreController()
		let browser = StubPeerBrowser()
		let resolver = StubEndpointResolver(
			resolved: ResolvedPeerEndpoint(host: "127.0.0.1", port: 53317)
		)
		let assertion = SpyBackgroundAssertion()
		let facade = RustAirShipCoreFacade(
			rustCore: rustCore,
			defaultAlias: "Stub Mac",
			defaultDeviceName: "Stub MacBook",
			browser: browser,
			endpointResolver: resolver,
			backgroundAssertion: assertion
		)

		let collected = Mutex<[LocalDeviceIdentity]>([])
		let streamTask = Task {
			for await identity in facade.identityStream {
				let count = collected.withLock { items -> Int in
					items.append(identity)
					return items.count
				}
				if count >= 4 { break }
			}
		}

		try await Task.sleep(for: .milliseconds(100))
		try await facade.updateAlias("Renamed Mac")
		try await facade.updateAvatarEmoji("🦊")
		try await facade.resetIdentity()
		_ = await streamTask.result

		let snapshots = collected.withLock { $0 }
		XCTAssertEqual(snapshots.count, 4)
		XCTAssertEqual(snapshots[0].displayAlias, "Stub Mac")
		XCTAssertEqual(snapshots[1].displayAlias, "Renamed Mac")
		XCTAssertEqual(snapshots[2].avatarEmoji, "🦊")
		XCTAssertEqual(snapshots[3].userNameId, "USER_RESET_NEW")
	}
}
