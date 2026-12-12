import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

final class DomainPortsContractTests: XCTestCase {
	func testAirShipDomainErrorMapsCoreBridgeErrorsLosslessly() {
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.emptyPayload),
			.emptyPayload
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.initializationFailed("boom")),
			.initializationFailed("boom")
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.peerNotFound("USER_123")),
			.peerNotFound("USER_123")
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.transferRejected("declined")),
			.transferRejected("declined")
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.networkUnavailable),
			.networkUnavailable
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.transferFailed("timeout")),
			.transferFailed("timeout")
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.transferCancelled),
			.transferCancelled
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.checksumMismatch("photo.jpg")),
			.checksumMismatch("photo.jpg")
		)
		XCTAssertEqual(
			AirShipDomainError.from(CoreBridgeError.invalidPayload("corrupt")),
			.invalidPayload("corrupt")
		)
	}

	func testAirShipDomainErrorProvidesNonEmptyDescriptions() {
		let allErrors: [AirShipDomainError] = [
			.emptyPayload,
			.initializationFailed("init"),
			.peerNotFound("USER_1"),
			.transferRejected("no"),
			.networkUnavailable,
			.transferFailed("io"),
			.transferCancelled,
			.checksumMismatch("file.bin"),
			.invalidPayload("bad"),
			.invalidInput("empty"),
			.authenticationRequired,
			.storageFailure("disk"),
			.unknown("other"),
		]

		for domainError in allErrors {
			XCTAssertFalse(
				(domainError.errorDescription ?? "").isEmpty,
				"Expected non-empty errorDescription for \(domainError)"
			)
		}
	}

	func testMockCoreBridgeConformsToAllFiveCorePorts() async throws {
		let bridge = MockCoreBridge(
			localUserNameId: "USER_PORT_TEST",
			localDisplayAlias: "Port Tester",
			localAvatarEmoji: "🚀",
			localDeviceName: "Test iPhone",
			localFingerprint: String(repeating: "a", count: 64)
		)

		let identityPort: any LocalIdentityPort = bridge
		let networkPort: any NetworkTransportPort = bridge
		let peerPort: any PeerDirectoryPort = bridge
		let senderPort: any PackageSenderPort = bridge
		let receiverPort: any PackageReceiverPort = bridge

		let initialIdentity = identityPort.currentIdentity()
		XCTAssertEqual(initialIdentity.userNameId, "USER_PORT_TEST")
		XCTAssertEqual(initialIdentity.displayAlias, "Port Tester")
		XCTAssertEqual(initialIdentity.avatarEmoji, "🚀")
		XCTAssertEqual(initialIdentity.deviceName, "Test iPhone")

		try await identityPort.updateAlias("Renamed Tester")
		XCTAssertEqual(identityPort.currentIdentity().displayAlias, "Renamed Tester")

		try await networkPort.start()
		try await networkPort.refreshDiscovery()
		try await networkPort.handleAppForegrounded()

		let newPeer = Peer(
			id: "USER_REMOTE_1",
			displayAlias: "Remote Peer",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: false,
			avatarEmoji: "🦊",
			deviceName: "Remote Mac"
		)
		try await peerPort.addPeer(newPeer)
		try await peerPort.setPeerTrust(id: "USER_REMOTE_1", isTrusted: true)
		let storedPeers = try await peerPort.listPeers()
		XCTAssertEqual(storedPeers.first(where: { $0.id == "USER_REMOTE_1" })?.isTrusted, true)

		let removed = try await peerPort.removePeer(id: "USER_REMOTE_1")
		XCTAssertTrue(removed)

		await senderPort.cancelOutgoingTransfer()
		await receiverPort.finishPackage(packageId: "pkg-none")
	}

	@MainActor
	func testHomeViewModelUsesOnlyLocalIdentityPort() async throws {
		let identityPort = FakeLocalIdentityPort(
			userNameId: "USER_HOME_ONLY",
			fingerprintHex: String(repeating: "c", count: 64)
		)
		let viewModel = HomeViewModel(identityPort: identityPort)

		XCTAssertEqual(viewModel.userNameId, "USER_HOME_ONLY")
		XCTAssertEqual(viewModel.fingerprint, String(repeating: "c", count: 64))

		try await identityPort.resetIdentity()
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertNotEqual(viewModel.userNameId, "USER_HOME_ONLY")
		XCTAssertEqual(viewModel.fingerprint, String(repeating: "f", count: 64))
	}

	@MainActor
	func testSendAndPeerSelectorViewModelsUseNarrowPorts() async {
		let peer = Peer(
			id: "USER_NEARBY_1",
			displayAlias: "Nearby Mac",
			fingerprintHex: String(repeating: "d", count: 64),
			isTrusted: false
		)
		let peerPort = FakePeerDirectoryPort(discoveredPeers: [peer])
		let senderPort = FakePackageSenderPort()
		let networkPort = FakeNetworkTransportPort()

		let sendViewModel = SendViewModel(
			peerDirectoryPort: peerPort,
			packageSenderPort: senderPort,
			networkTransportPort: networkPort
		)
		sendViewModel.addTextAttachment(textSnippet: "Hello Narrow Ports")
		await sendViewModel.dispatchPackage(to: "USER_NEARBY_1")
		XCTAssertEqual(sendViewModel.transferState, .completed)
		XCTAssertEqual(senderPort.sentPackages.count, 1)

		let selector = sendViewModel.makePeerSelectorViewModel()
		await selector.loadNearbyPeers()
		XCTAssertEqual(selector.nearbyPeers.map(\.id), ["USER_NEARBY_1"])
		await selector.refreshNearbyPeers()
		XCTAssertEqual(networkPort.refreshDiscoveryCount, 1)
	}

	@MainActor
	func testReceiveViewModelUsesNarrowPorts() async {
		let identityPort = FakeLocalIdentityPort(
			userNameId: "USER_RECEIVER",
			displayAlias: "Receiver iPad"
		)
		let peerPort = FakePeerDirectoryPort()
		let receiverPort = FakePackageReceiverPort()
		let networkPort = FakeNetworkTransportPort()

		let viewModel = ReceiveViewModel(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			packageReceiverPort: receiverPort,
			networkTransportPort: networkPort
		)

		XCTAssertEqual(viewModel.localUserNameId, "USER_RECEIVER")
		XCTAssertEqual(viewModel.localDisplayAlias, "Receiver iPad")

		await viewModel.refreshNearbyPeers()
		XCTAssertEqual(networkPort.refreshDiscoveryCount, 1)
	}

	@MainActor
	func testTrustListAndSyncCoordinatorsUseNarrowPorts() async throws {
		let identityPort = FakeLocalIdentityPort(userNameId: "USER_LOCAL_TRUST")
		let peerPort = FakePeerDirectoryPort()
		let networkPort = FakeNetworkTransportPort()
		let account = AuthenticatedAccount(uid: "uid-trust", email: "trust@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))

		let trustViewModel = TrustListViewModel(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			networkTransportPort: networkPort,
			authSessionProvider: authProvider
		)
		XCTAssertEqual(trustViewModel.localUserNameId, "USER_LOCAL_TRUST")
		trustViewModel.newUserIdInput = "USER_FRIEND_1"
		await trustViewModel.submitNewUser()
		XCTAssertEqual(trustViewModel.peers.map(\.id), ["USER_FRIEND_1"])

		let deviceRegistry = InMemoryDeviceRegistry(authSessionProvider: authProvider)
		let deviceCoordinator = AccountDeviceRegistryCoordinator(
			identityPort: identityPort,
			authSessionProvider: authProvider,
			deviceRegistry: deviceRegistry
		)
		await deviceCoordinator.syncCurrentDeviceIfSignedIn()
		XCTAssertEqual(deviceCoordinator.currentOwnDeviceIds(), ["USER_LOCAL_TRUST"])

		let contactsStore = InMemoryTrustedContactsStore()
		let contactsCoordinator = TrustedContactsSyncCoordinator(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			authSessionProvider: authProvider,
			trustedContactsStore: contactsStore
		)
		await contactsCoordinator.revokeLocalSavedPeers()
		let remaining = try await peerPort.listPeers()
		XCTAssertTrue(remaining.isEmpty)
	}

	@MainActor
	func testSettingsViewModelAndAdaptersUseNarrowPorts() async throws {
		let identityPort = FakeLocalIdentityPort(
			userNameId: "USER_SETTINGS",
			displayAlias: "Settings Device",
			fingerprintHex: String(repeating: "e", count: 64)
		)
		let networkPort = FakeNetworkTransportPort(initialState: .active)
		let peerPort = FakePeerDirectoryPort()

		let settingsViewModel = SettingsViewModel(
			identityPort: identityPort,
			networkTransportPort: networkPort,
			peerDirectoryPort: peerPort
		)
		XCTAssertEqual(settingsViewModel.deviceAlias, "Settings Device")
		XCTAssertEqual(settingsViewModel.certificateFingerprint, String(repeating: "e", count: 64))

		settingsViewModel.deviceAlias = "Updated Alias"
		await settingsViewModel.performSaveAlias()
		XCTAssertEqual(identityPort.currentIdentity().displayAlias, "Updated Alias")

		await settingsViewModel.performReconnectNetworkInterface()
		XCTAssertEqual(networkPort.restartCount, 1)

		let trustRevoker = CoreBridgeTrustRevoker(peerDirectoryPort: peerPort)
		try await trustRevoker.revokeCloudTrustSession()
		XCTAssertEqual(peerPort.revokeCloudTrustCount, 1)
	}
}
