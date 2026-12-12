import Foundation
import Network
import XCTest
import dnssd

@testable import AirShipDomain
@testable import AirShipCoreBridge
@testable import FeatureTransfer
@testable import FeatureSettings
import AirShipTestSupport

private actor RecordingPortAdvertiser: BonjourPortAdvertising {
	private(set) var lastPort: UInt16?
	private(set) var lastIdentity: LocalDeviceIdentity?

	func startAdvertising(
		identity: LocalDeviceIdentity,
		port: UInt16,
		onStateChange: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async throws {
		lastIdentity = identity
		lastPort = port
		onStateChange(.active)
	}

	func stopAdvertising() async {
		lastPort = nil
	}

	func currentAdvertisedPort() async -> UInt16? {
		return lastPort
	}
}

private actor LoopbackPeerBrowser: PeerBrowserProtocol {
	private var targetRecord: DiscoveredPeerRecord?

	func setTargetPeer(_ peer: PeerBridgeModel, port: UInt16) {
		guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
		targetRecord = DiscoveredPeerRecord(
			peerModel: peer,
			endpoint: .hostPort(host: .ipv4(.loopback), port: nwPort),
			prefersWifiInterface: true
		)
	}

	func startBrowsing(
		localUserNameId: String,
		onPeersChanged: @escaping @Sendable ([DiscoveredPeerRecord]) -> Void,
		onFailure: @escaping @Sendable (NetworkInterfaceState) -> Void
	) async {
		if let targetRecord {
			onPeersChanged([targetRecord])
		} else {
			onPeersChanged([])
		}
	}

	func stopBrowsing() async {}

	func currentDiscoveredPeers() async -> [DiscoveredPeerRecord] {
		return targetRecord.map { [$0] } ?? []
	}

	func endpoint(forPeerId peerId: String) async -> NWEndpoint? {
		guard targetRecord?.peerModel.id == peerId else { return nil }
		return targetRecord?.endpoint
	}
}

private final class NoopBackgroundAssertion: BackgroundTaskAsserting, @unchecked Sendable {
	func begin(name: String) async -> BackgroundTaskToken {
		BackgroundTaskToken(rawIdentifier: 1)
	}

	func end(_ token: BackgroundTaskToken) async {}
}

private final class ProgressRecorder: @unchecked Sendable {
	private let lock = NSLock()
	private var recordedPhases: [TransferProgressPhase] = []

	func append(_ update: TransferProgressUpdate) {
		lock.withLock { recordedPhases.append(update.phase) }
	}

	func phases() -> [TransferProgressPhase] {
		return lock.withLock { recordedPhases }
	}
}

final class RustCoreBridgeIntegrationTests: XCTestCase {
	private func makeTempDirectoryURL(label: String) throws -> URL {
		let directoryURL = FileManager.default.temporaryDirectory
			.appendingPathComponent("AirShipRustBridge_\(label)_\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
		addTeardownBlock {
			try? FileManager.default.removeItem(at: directoryURL)
		}
		return directoryURL
	}

	private func nextIncomingEvent(
		from iterator: inout AsyncStream<IncomingPackageEvent>.AsyncIterator
	) async throws -> IncomingPackageEvent {
		let event = await iterator.next()
		return try XCTUnwrap(event, "Expected an incoming package event")
	}

	func testBonjourEndpointResolverHostPortVariants() async throws {
		let resolver = BonjourEndpointResolver()
		let port = try XCTUnwrap(NWEndpoint.Port(rawValue: 53318))

		let ipv4Resolved = try await resolver.resolve(
			endpoint: .hostPort(host: .ipv4(.loopback), port: port)
		)
		XCTAssertEqual(ipv4Resolved, ResolvedPeerEndpoint(host: "127.0.0.1", port: 53318))

		let ipv6Resolved = try await resolver.resolve(
			endpoint: .hostPort(host: .ipv6(.loopback), port: port)
		)
		XCTAssertEqual(ipv6Resolved, ResolvedPeerEndpoint(host: "::1", port: 53318))

		let namedResolved = try await resolver.resolve(
			endpoint: .hostPort(host: .name("peer.local", nil), port: port)
		)
		XCTAssertEqual(namedResolved, ResolvedPeerEndpoint(host: "peer.local", port: 53318))
	}

	func testFfiErrorMappingThroughRustBridgeCalls() async throws {
		let storageURL = try makeTempDirectoryURL(label: "err_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "err_downloads")
		let browser = LoopbackPeerBrowser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Error Probe",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: browser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		do {
			try await bridge.setPeerTrust(peerIdentifier: "USER_MISSING", isTrusted: true)
			XCTFail("Expected peerNotFound error")
		} catch let error as CoreBridgeError {
			XCTAssertEqual(error, .peerNotFound("USER_MISSING"))
		}

		let targetPeer = PeerBridgeModel(
			id: "USER_TARGET01",
			displayAlias: "Target",
			fingerprintHex: String(repeating: "f", count: 64),
			isTrusted: false
		)
		await browser.setTargetPeer(targetPeer, port: 53318)
		do {
			try await bridge.sendPackage(to: targetPeer.id, items: []) { _ in }
			XCTFail("Expected invalidPayload error for empty package")
		} catch let error as CoreBridgeError {
			guard case .invalidPayload = error else {
				XCTFail("Expected invalidPayload, got \(error)")
				return
			}
		}

		let fallbackMapped = mapFfiError(NSError(domain: "AirShipTest", code: 99))
		guard case .transferFailed = fallbackMapped else {
			XCTFail("Expected transferFailed fallback mapping")
			return
		}
	}

	func testPersistentIdentityAndPeerStorageAcrossReload() async throws {
		let storageURL = try makeTempDirectoryURL(label: "identity_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "identity_downloads")

		let firstBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Rust iPhone",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		let initialId = firstBridge.getLocalUserNameId()
		let initialFingerprint = firstBridge.getLocalFingerprint()
		XCTAssertTrue(initialId.hasPrefix("USER_"))
		XCTAssertEqual(initialFingerprint.count, 64)
		XCTAssertEqual(firstBridge.getLocalDisplayAlias(), "Rust iPhone")

		try await firstBridge.updateLocalAlias("Renamed iPhone")
		XCTAssertEqual(firstBridge.getLocalDisplayAlias(), "Renamed iPhone")

		let peerFingerprint = String(repeating: "a", count: 64)
		try await firstBridge.addPeer(
			identifier: "USER_TRUSTED01",
			alias: "Alice Mac",
			fingerprintHex: peerFingerprint,
			isTrusted: false
		)
		try await firstBridge.setPeerTrust(peerIdentifier: "USER_TRUSTED01", isTrusted: true)

		let reloadedBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Ignored Default",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		XCTAssertEqual(reloadedBridge.getLocalUserNameId(), initialId)
		XCTAssertEqual(reloadedBridge.getLocalDisplayAlias(), "Renamed iPhone")

		let peers = try await reloadedBridge.listPeers()
		XCTAssertEqual(peers.count, 1)
		XCTAssertEqual(peers[0].isTrusted, true)

		let removed = try await reloadedBridge.removePeer(identifier: "USER_TRUSTED01")
		XCTAssertTrue(removed)
		let peersAfterDelete = try await reloadedBridge.listPeers()
		XCTAssertTrue(peersAfterDelete.isEmpty)

		try await reloadedBridge.resetLocalIdentity()
		XCTAssertNotEqual(reloadedBridge.getLocalUserNameId(), initialId)
		XCTAssertEqual(reloadedBridge.getLocalDisplayAlias(), "Renamed iPhone")
	}

	func testLoopbackSendAndSelectiveDownloadThroughRustCore() async throws {
		let senderStorage = try makeTempDirectoryURL(label: "sender_storage")
		let senderDownloads = try makeTempDirectoryURL(label: "sender_downloads")
		let receiverStorage = try makeTempDirectoryURL(label: "receiver_storage")
		let receiverDownloads = try makeTempDirectoryURL(label: "receiver_downloads")

		let receiverAdvertiser = RecordingPortAdvertiser()
		let receiverBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: receiverStorage,
			downloadsDirectoryURL: receiverDownloads,
			defaultAlias: "Receiver Device",
			portAdvertiser: receiverAdvertiser,
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		try await receiverBridge.startBroadcasting()
		let advertisedPort = await receiverAdvertiser.currentAdvertisedPort()
		let listeningPort = try XCTUnwrap(advertisedPort)

		let senderBrowser = LoopbackPeerBrowser()
		let receiverPeer = PeerBridgeModel(
			id: receiverBridge.getLocalUserNameId(),
			displayAlias: receiverBridge.getLocalDisplayAlias(),
			fingerprintHex: receiverBridge.getLocalFingerprint(),
			isTrusted: false
		)
		await senderBrowser.setTargetPeer(receiverPeer, port: listeningPort)

		let senderBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: senderStorage,
			downloadsDirectoryURL: senderDownloads,
			defaultAlias: "Sender Device",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: senderBrowser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		let payloadBytes = Data(repeating: 0x3C, count: 140_000)
		let sourceFileURL = senderStorage.appendingPathComponent("payload.bin")
		try payloadBytes.write(to: sourceFileURL)

		let outgoingItems = [
			OutgoingTransferItem(
				id: "file_item",
				name: "payload.bin",
				byteSize: Int64(payloadBytes.count),
				mimeType: "application/octet-stream",
				isTextSnippet: false,
				payloadSource: .fileURL(sourceFileURL)
			),
			OutgoingTransferItem(
				id: "text_item",
				name: "note.txt",
				byteSize: 13,
				mimeType: "text/plain",
				isTextSnippet: true,
				payloadSource: .textContent("Hello RustFFI")
			),
		]

		let incomingStream = receiverBridge.observeIncomingPackageEvents()
		var incomingIterator = incomingStream.makeAsyncIterator()
		let senderProgress = ProgressRecorder()

		let sendTask = Task {
			try await senderBridge.sendPackage(to: receiverPeer.id, items: outgoingItems) { update in
				senderProgress.append(update)
			}
		}

		let firstEvent = try await nextIncomingEvent(from: &incomingIterator)
		guard case .offerReceived(let offer) = firstEvent else {
			XCTFail("Expected offerReceived event, got \(firstEvent)")
			return
		}
		XCTAssertEqual(offer.senderAlias, "Sender Device")
		XCTAssertEqual(offer.items.count, 2)

		let receiverProgress = ProgressRecorder()
		let textBatch = try await receiverBridge.downloadIncomingItems(
			packageId: offer.id,
			itemIds: ["text_item"]
		) { update in
			receiverProgress.append(update)
		}
		XCTAssertEqual(textBatch.count, 1)
		XCTAssertEqual(textBatch[0].textContent, "Hello RustFFI")

		let fileBatch = try await receiverBridge.downloadIncomingItems(
			packageId: offer.id,
			itemIds: ["file_item"]
		) { update in
			receiverProgress.append(update)
		}
		XCTAssertEqual(fileBatch.count, 1)
		let savedURL = try XCTUnwrap(fileBatch[0].savedFileURL)
		XCTAssertEqual(try Data(contentsOf: savedURL), payloadBytes)

		try await sendTask.value
		XCTAssertTrue(senderProgress.phases().contains(.completed))
		XCTAssertTrue(receiverProgress.phases().contains(.completed))
		try await receiverBridge.stopBroadcasting()
	}

	func testLoopbackRejectAndSenderCancellationThroughRustCore() async throws {
		let senderStorage = try makeTempDirectoryURL(label: "cancel_sender_storage")
		let senderDownloads = try makeTempDirectoryURL(label: "cancel_sender_downloads")
		let receiverStorage = try makeTempDirectoryURL(label: "cancel_receiver_storage")
		let receiverDownloads = try makeTempDirectoryURL(label: "cancel_receiver_downloads")

		let receiverAdvertiser = RecordingPortAdvertiser()
		let receiverBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: receiverStorage,
			downloadsDirectoryURL: receiverDownloads,
			defaultAlias: "Receiver",
			portAdvertiser: receiverAdvertiser,
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		try await receiverBridge.startBroadcasting()
		let advertisedPort = await receiverAdvertiser.currentAdvertisedPort()
		let listeningPort = try XCTUnwrap(advertisedPort)

		let senderBrowser = LoopbackPeerBrowser()
		let receiverPeer = PeerBridgeModel(
			id: receiverBridge.getLocalUserNameId(),
			displayAlias: receiverBridge.getLocalDisplayAlias(),
			fingerprintHex: receiverBridge.getLocalFingerprint(),
			isTrusted: false
		)
		await senderBrowser.setTargetPeer(receiverPeer, port: listeningPort)

		let senderBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: senderStorage,
			downloadsDirectoryURL: senderDownloads,
			defaultAlias: "Sender",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: senderBrowser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		let incomingStream = receiverBridge.observeIncomingPackageEvents()
		var incomingIterator = incomingStream.makeAsyncIterator()
		let item = OutgoingTransferItem(
			id: "note_1",
			name: "note.txt",
			byteSize: 4,
			mimeType: "text/plain",
			isTextSnippet: true,
			payloadSource: .textContent("ping")
		)

		// 1. Receiver rejects offer
		let rejectTask = Task {
			try await senderBridge.sendPackage(to: receiverPeer.id, items: [item]) { _ in }
		}
		let rejectOfferEvent = try await nextIncomingEvent(from: &incomingIterator)
		guard case .offerReceived(let rejectOffer) = rejectOfferEvent else {
			XCTFail("Expected offerReceived")
			return
		}
		await receiverBridge.rejectIncomingPackage(packageId: rejectOffer.id, reason: "Declined")
		do {
			try await rejectTask.value
			XCTFail("Expected transferRejected error")
		} catch let error as CoreBridgeError {
			XCTAssertEqual(error, .transferRejected("Declined"))
		}

		// 2. Sender cancels while awaiting approval
		let cancelTask = Task {
			try await senderBridge.sendPackage(to: receiverPeer.id, items: [item]) { _ in }
		}
		let cancelOfferEvent = try await nextIncomingEvent(from: &incomingIterator)
		guard case .offerReceived(let cancelOffer) = cancelOfferEvent else {
			XCTFail("Expected second offerReceived")
			return
		}
		await senderBridge.cancelOutgoingTransfer()
		do {
			try await cancelTask.value
			XCTFail("Expected transferCancelled error")
		} catch let error as CoreBridgeError {
			XCTAssertEqual(error, .transferCancelled)
		}

		let cancelledEvent = try await nextIncomingEvent(from: &incomingIterator)
		XCTAssertEqual(
			cancelledEvent,
			.cancelledBySender(packageId: cancelOffer.id, senderAlias: "Sender")
		)
		try await receiverBridge.stopBroadcasting()
	}

	func testOfflineStoredTrustedPeersDoNotAppearInDiscoveredPeers() async throws {
		let storageURL = try makeTempDirectoryURL(label: "discovered_filter_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "discovered_filter_downloads")
		let browser = LoopbackPeerBrowser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Local Device",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: browser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		var discoveredIterator = bridge.observeDiscoveredPeers().makeAsyncIterator()
		let initialDiscovered = await discoveredIterator.next()
		XCTAssertEqual(initialDiscovered, [])

		try await bridge.addPeer(
			identifier: "USER_OFFLINE_BOB",
			alias: "Offline Bob",
			fingerprintHex: String(repeating: "a", count: 64),
			isTrusted: false
		)
		let observedAfterAdd = await discoveredIterator.next()
		XCTAssertEqual(observedAfterAdd, [])

		try await bridge.setPeerTrust(peerIdentifier: "USER_OFFLINE_BOB", isTrusted: true)
		let observedAfterTrust = await discoveredIterator.next()
		XCTAssertEqual(observedAfterTrust, [])

		let allStoredPeers = try await bridge.listPeers()
		XCTAssertEqual(allStoredPeers.map(\.id), ["USER_OFFLINE_BOB"])
		XCTAssertEqual(allStoredPeers.first?.isTrusted, true)

		let discoveredAfterAdd = try await bridge.listDiscoveredPeers()
		XCTAssertTrue(discoveredAfterAdd.isEmpty)

		let onlinePeer = PeerBridgeModel(
			id: "USER_ONLINE_ALICE",
			displayAlias: "Online Alice",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: false
		)
		await browser.setTargetPeer(onlinePeer, port: 53319)
		try await bridge.startBroadcasting()

		let observedWithOnline = await discoveredIterator.next()
		XCTAssertEqual(observedWithOnline?.map(\.id), ["USER_ONLINE_ALICE"])

		try await bridge.setPeerTrust(peerIdentifier: "USER_ONLINE_ALICE", isTrusted: true)
		let observedWithOnlineTrusted = await discoveredIterator.next()
		XCTAssertEqual(observedWithOnlineTrusted?.map(\.id), ["USER_ONLINE_ALICE"])
		XCTAssertEqual(observedWithOnlineTrusted?.first?.isTrusted, true)

		let discoveredNow = try await bridge.listDiscoveredPeers()
		XCTAssertEqual(discoveredNow.map(\.id), ["USER_ONLINE_ALICE"])

		let allPeersNow = try await bridge.listPeers()
		XCTAssertEqual(allPeersNow.map(\.id), ["USER_OFFLINE_BOB", "USER_ONLINE_ALICE"])

		try await bridge.stopBroadcasting()
	}

	func testDiscoveredAliasRefreshesStoredPeerAliasWhenFingerprintMatches() async throws {
		let storageURL = try makeTempDirectoryURL(label: "alias_refresh_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "alias_refresh_downloads")
		let browser = LoopbackPeerBrowser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Physical iPhone",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: browser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		let matchingFingerprint = String(repeating: "b", count: 64)
		try await bridge.addPeer(
			identifier: "USER_SIM_01",
			alias: "iPhone 18 Pro Max",
			fingerprintHex: matchingFingerprint,
			isTrusted: true
		)

		let updatedOnlinePeer = PeerBridgeModel(
			id: "USER_SIM_01",
			displayAlias: "SimUser",
			fingerprintHex: matchingFingerprint,
			isTrusted: false,
			avatarEmoji: "🚀"
		)
		await browser.setTargetPeer(updatedOnlinePeer, port: 53320)

		var discoveredIterator = bridge.observeDiscoveredPeers().makeAsyncIterator()
		_ = await discoveredIterator.next()
		try await bridge.startBroadcasting()
		let observedUpdated = await discoveredIterator.next()
		XCTAssertEqual(observedUpdated?.first?.displayAlias, "SimUser")
		XCTAssertEqual(observedUpdated?.first?.avatarEmoji, "🚀")
		XCTAssertEqual(observedUpdated?.first?.isTrusted, true)

		try await bridge.stopBroadcasting()
		let offlinePeersAfterStop = try await bridge.listPeers()
		XCTAssertEqual(offlinePeersAfterStop.count, 1)
		XCTAssertEqual(offlinePeersAfterStop.first?.displayAlias, "SimUser")
		XCTAssertEqual(offlinePeersAfterStop.first?.avatarEmoji, "🚀")
		XCTAssertEqual(offlinePeersAfterStop.first?.isTrusted, true)

		let spoofedPeer = PeerBridgeModel(
			id: "USER_SIM_01",
			displayAlias: "SpoofedName",
			fingerprintHex: String(repeating: "c", count: 64),
			isTrusted: false,
			avatarEmoji: "👾"
		)
		await browser.setTargetPeer(spoofedPeer, port: 53321)
		try await bridge.startBroadcasting()
		_ = await discoveredIterator.next()
		try await bridge.stopBroadcasting()

		let persistedAfterSpoof = try await bridge.listPeers()
		XCTAssertEqual(persistedAfterSpoof.first?.displayAlias, "SimUser")
		XCTAssertEqual(persistedAfterSpoof.first?.avatarEmoji, "🚀")
	}

	func testUpdateLocalAvatarEmojiPersistsAndAdvertisesOnRestart() async throws {
		let storageURL = try makeTempDirectoryURL(label: "emoji_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "emoji_downloads")
		let advertiser = RecordingPortAdvertiser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Emoji Device",
			portAdvertiser: advertiser,
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		XCTAssertEqual(bridge.getLocalAvatarEmoji(), TransferProtocolConstants.defaultAvatarEmoji)
		try await bridge.startBroadcasting()
		let initialAdvertised = await advertiser.lastIdentity
		XCTAssertEqual(
			initialAdvertised?.avatarEmoji, TransferProtocolConstants.defaultAvatarEmoji)

		try await bridge.updateLocalAvatarEmoji("🦊")
		XCTAssertEqual(bridge.getLocalAvatarEmoji(), "🦊")
		let updatedAdvertised = await advertiser.lastIdentity
		XCTAssertEqual(updatedAdvertised?.avatarEmoji, "🦊")

		try await bridge.stopBroadcasting()
		let reloadedBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Ignored",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		XCTAssertEqual(reloadedBridge.getLocalAvatarEmoji(), "🦊")
	}

	func testBonjourTxtRecordEncodesTruncatesAndParsesDeviceName() throws {
		let longName = String(repeating: "🚀", count: 20)
		let truncated = truncatedUtf8Prefix(
			longName,
			maxBytes: TransferProtocolConstants.maxTxtDeviceNameUtf8Bytes
		)
		XCTAssertLessThanOrEqual(
			truncated.utf8.count,
			TransferProtocolConstants.maxTxtDeviceNameUtf8Bytes
		)
		XCTAssertEqual(truncated, String(repeating: "🚀", count: 16))

		let identity = LocalDeviceIdentity(
			userNameId: "USER_DEVTXT1",
			displayAlias: "Felix",
			fingerprintHex: String(repeating: "d", count: 64),
			publicKeyBytes: Data([0x01, 0x02]),
			avatarEmoji: "🦊",
			deviceName: "  Felix's iPhone 16 Pro  "
		)
		let txtData = buildEncodedTxtRecord(for: identity)
		let decodedDeviceName = txtData.withUnsafeBytes { buffer -> String? in
			var valueLength: UInt8 = 0
			guard
				let valuePointer = TXTRecordGetValuePtr(
					UInt16(buffer.count),
					buffer.baseAddress,
					TransferProtocolConstants.txtDeviceNameKey,
					&valueLength
				)
			else {
				return nil
			}
			let valueData = Data(bytes: valuePointer, count: Int(valueLength))
			return String(data: valueData, encoding: .utf8)
		}
		XCTAssertEqual(decodedDeviceName, "Felix's iPhone 16 Pro")

		let txtRecord = NWTXTRecord([
			TransferProtocolConstants.txtPeerIdKey: "USER_DEVTXT1",
			TransferProtocolConstants.txtAliasKey: "Felix",
			TransferProtocolConstants.txtAvatarEmojiKey: "🦊",
			TransferProtocolConstants.txtDeviceNameKey: "Felix's iPhone 16 Pro",
			TransferProtocolConstants.txtFingerprintKey: String(repeating: "d", count: 64),
		])
		let parsedPeer = parsePeerModel(
			serviceName: "USER_DEVTXT1",
			txtRecord: txtRecord,
			localUserNameId: "USER_LOCAL"
		)
		XCTAssertEqual(parsedPeer?.deviceName, "Felix's iPhone 16 Pro")
		XCTAssertEqual(parsedPeer?.displayAlias, "Felix")
		XCTAssertEqual(parsedPeer?.avatarEmoji, "🦊")
	}

	func testUpdateLocalDeviceNameSeedsPersistsAndAdvertisesOnRestart() async throws {
		let storageURL = try makeTempDirectoryURL(label: "devname_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "devname_downloads")
		let advertiser = RecordingPortAdvertiser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Felix",
			defaultDeviceName: "iPhone",
			portAdvertiser: advertiser,
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		XCTAssertEqual(bridge.getLocalDeviceName(), "iPhone")
		try await bridge.startBroadcasting()
		let initialAdvertised = await advertiser.lastIdentity
		XCTAssertEqual(initialAdvertised?.deviceName, "iPhone")

		try await bridge.updateLocalDeviceName("  Felix's iPhone  ")
		XCTAssertEqual(bridge.getLocalDeviceName(), "Felix's iPhone")
		let updatedAdvertised = await advertiser.lastIdentity
		XCTAssertEqual(updatedAdvertised?.deviceName, "Felix's iPhone")

		try await bridge.updateLocalAlias("Felix Account")
		try await bridge.updateLocalAvatarEmoji("🚀")
		XCTAssertEqual(bridge.getLocalDeviceName(), "Felix's iPhone")

		try await bridge.stopBroadcasting()
		let reloadedBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Ignored",
			defaultDeviceName: "ShouldNotOverwrite",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		XCTAssertEqual(reloadedBridge.getLocalDeviceName(), "Felix's iPhone")
		XCTAssertEqual(reloadedBridge.getLocalDisplayAlias(), "Felix Account")

		try await reloadedBridge.resetLocalIdentity()
		XCTAssertEqual(reloadedBridge.getLocalDeviceName(), "Felix's iPhone")
	}

	func testDiscoveredDeviceNameRefreshesAndPreservesStoredPeerMetadata() async throws {
		let storageURL = try makeTempDirectoryURL(label: "devname_peer_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "devname_peer_downloads")
		let browser = LoopbackPeerBrowser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Local",
			defaultDeviceName: "Local Mac",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: browser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		let matchingFingerprint = String(repeating: "e", count: 64)
		try await bridge.addPeer(
			identifier: "USER_PEER_DEV1",
			alias: "Alice",
			fingerprintHex: matchingFingerprint,
			isTrusted: true,
			avatarEmoji: "😊",
			deviceName: "Alice's iPad"
		)

		let discoveredWithEmptyDeviceName = PeerBridgeModel(
			id: "USER_PEER_DEV1",
			displayAlias: "Alice",
			fingerprintHex: matchingFingerprint,
			isTrusted: false,
			avatarEmoji: "😊",
			deviceName: ""
		)
		await browser.setTargetPeer(discoveredWithEmptyDeviceName, port: 53322)

		var discoveredIterator = bridge.observeDiscoveredPeers().makeAsyncIterator()
		_ = await discoveredIterator.next()
		try await bridge.startBroadcasting()
		let preservedDiscovered = await discoveredIterator.next()
		XCTAssertEqual(preservedDiscovered?.first?.deviceName, "Alice's iPad")

		let discoveredWithUpdatedDeviceName = PeerBridgeModel(
			id: "USER_PEER_DEV1",
			displayAlias: "Alice",
			fingerprintHex: matchingFingerprint,
			isTrusted: false,
			avatarEmoji: "😊",
			deviceName: "Alice's iPhone 16"
		)
		await browser.setTargetPeer(discoveredWithUpdatedDeviceName, port: 53323)
		try await bridge.restartNetworkInterface()
		let refreshedDiscovered = await discoveredIterator.next()
		XCTAssertEqual(refreshedDiscovered?.first?.deviceName, "Alice's iPhone 16")

		try await bridge.stopBroadcasting()
		let storedAfterStop = try await bridge.listPeers()
		XCTAssertEqual(storedAfterStop.first?.deviceName, "Alice's iPhone 16")
	}

	func testMockCoreBridgeDeviceNameLifecycle() async throws {
		let mockBridge = MockCoreBridge(localDeviceName: "Mock iPhone")
		XCTAssertEqual(mockBridge.getLocalDeviceName(), "Mock iPhone")

		try await mockBridge.updateLocalDeviceName("  Mock iPad  ")
		XCTAssertEqual(mockBridge.getLocalDeviceName(), "Mock iPad")

		try await mockBridge.addPeer(
			identifier: "USER_MOCK_1",
			alias: "Bob",
			fingerprintHex: String(repeating: "1", count: 64),
			isTrusted: false,
			avatarEmoji: "🦊",
			deviceName: "Bob's Mac"
		)
		let peers = try await mockBridge.listPeers()
		XCTAssertEqual(peers.first?.deviceName, "Bob's Mac")

		try await mockBridge.setPeerTrust(peerIdentifier: "USER_MOCK_1", isTrusted: true)
		let trustedPeers = try await mockBridge.listPeers()
		XCTAssertEqual(trustedPeers.first?.isTrusted, true)
		XCTAssertEqual(trustedPeers.first?.deviceName, "Bob's Mac")
	}

	func testAppleDeviceModelResolverMapsPhysicalAndSimulatorIdentifiers() async throws {
		XCTAssertEqual(appleDeviceMarketingName(forModelIdentifier: "iPhone17,1"), "iPhone 16 Pro")
		XCTAssertEqual(appleDeviceMarketingName(forModelIdentifier: "iPhone18,2"), "iPhone 17 Pro Max")
		XCTAssertEqual(appleDeviceMarketingName(forModelIdentifier: "iPhone19,2"), "iPhone 18 Pro")
		XCTAssertEqual(appleDeviceMarketingName(forModelIdentifier: "iPhone19,3"), "iPhone 18 Pro Max")
		XCTAssertEqual(
			appleDeviceMarketingName(forModelIdentifier: "iPad16,5"), "iPad Pro 13-inch (M4)")
		XCTAssertNil(appleDeviceMarketingName(forModelIdentifier: "iPhone99,1"))

		// Physical device lookup
		XCTAssertEqual(
			resolveAppleDeviceDisplayName(
				hardwareIdentifier: "iPhone19,3",
				simulatorModelIdentifier: nil,
				simulatorDeviceName: nil,
				fallbackModel: "iPhone"
			),
			"iPhone 18 Pro Max"
		)

		// Simulator uses SIMULATOR_MODEL_IDENTIFIER first, then SIMULATOR_DEVICE_NAME for newer sims
		XCTAssertEqual(
			resolveAppleDeviceDisplayName(
				hardwareIdentifier: "arm64",
				simulatorModelIdentifier: "iPhone19,2",
				simulatorDeviceName: "Custom Sim",
				fallbackModel: "iPhone"
			),
			"iPhone 18 Pro"
		)
		XCTAssertEqual(
			resolveAppleDeviceDisplayName(
				hardwareIdentifier: "arm64",
				simulatorModelIdentifier: "iPhone99,1",
				simulatorDeviceName: "iPhone 20 Ultra",
				fallbackModel: "iPhone"
			),
			"iPhone 20 Ultra"
		)

		// Generic fallback "iPhone" upgrades when a detailed device name is resolved, without clobbering custom names
		let storageURL = try makeTempDirectoryURL(label: "upgrade_devname_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "upgrade_devname_downloads")
		let initialBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Felix",
			defaultDeviceName: "iPhone",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		XCTAssertEqual(initialBridge.getLocalDeviceName(), "iPhone")

		let upgradedBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Felix",
			defaultDeviceName: "iPhone 18 Pro Max",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		XCTAssertEqual(upgradedBridge.getLocalDeviceName(), "iPhone 18 Pro Max")

		let customPreservedBridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Felix",
			defaultDeviceName: "ShouldNotOverwriteSpecificModel",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: LoopbackPeerBrowser(),
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)
		XCTAssertEqual(customPreservedBridge.getLocalDeviceName(), "iPhone 18 Pro Max")
	}

	func testRustBridgeTracksIsSavedAcrossStoredAndDiscoveredPeers() async throws {
		let storageURL = try makeTempDirectoryURL(label: "is_saved_storage")
		let downloadsURL = try makeTempDirectoryURL(label: "is_saved_downloads")
		let browser = LoopbackPeerBrowser()
		let bridge = try RustAirShipCoreBridge(
			storageDirectoryURL: storageURL,
			downloadsDirectoryURL: downloadsURL,
			defaultAlias: "Physical iPhone",
			portAdvertiser: RecordingPortAdvertiser(),
			browser: browser,
			backgroundAssertion: NoopBackgroundAssertion(),
			bindHost: "127.0.0.1"
		)

		let onlinePeer = PeerBridgeModel(
			id: "USER_LAN_ALICE",
			displayAlias: "Alice",
			fingerprintHex: String(repeating: "a", count: 64),
			isTrusted: false
		)
		await browser.setTargetPeer(onlinePeer, port: 53321)
		try await bridge.startBroadcasting()
		let discoveryDeadline = ContinuousClock.now + .seconds(1)
		while ContinuousClock.now < discoveryDeadline {
			let peers = try await bridge.listPeers()
			if peers.contains(where: { $0.id == "USER_LAN_ALICE" }) { break }
			try await Task.sleep(for: .milliseconds(10))
		}

		let initialDiscovered = try await bridge.listPeers()
		XCTAssertEqual(initialDiscovered.first(where: { $0.id == "USER_LAN_ALICE" })?.isSaved, false)

		try await bridge.setPeerTrust(peerIdentifier: "USER_LAN_ALICE", isTrusted: true)
		try await bridge.addPeer(
			identifier: "USER_OFFLINE_BOB",
			alias: "Bob",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: true
		)

		let savedPeers = try await bridge.listPeers()
		XCTAssertEqual(savedPeers.first(where: { $0.id == "USER_LAN_ALICE" })?.isSaved, true)
		XCTAssertEqual(savedPeers.first(where: { $0.id == "USER_OFFLINE_BOB" })?.isSaved, true)

		_ = try await bridge.removePeer(identifier: "USER_LAN_ALICE")
		_ = try await bridge.removePeer(identifier: "USER_OFFLINE_BOB")

		let peersAfterRemove = try await bridge.listPeers()
		XCTAssertEqual(peersAfterRemove.map(\.id), ["USER_LAN_ALICE"])
		XCTAssertEqual(peersAfterRemove.first?.isSaved, false)
		XCTAssertEqual(peersAfterRemove.first?.isTrusted, false)

		try await bridge.stopBroadcasting()
	}
}
