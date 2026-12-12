import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Auto-Download & Trust Revocation Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

@MainActor
final class AutoDownloadAndTrustRevocationTests: XCTestCase {
	private func makeIsolatedStore(
		prefix: String,
		defaultUsernameProvider: @escaping @Sendable () -> String
	) -> LocalUserAccountStore {
		let suiteName = "\(prefix).\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		return LocalUserAccountStore(
			suiteName: suiteName,
			defaultUsernameProvider: defaultUsernameProvider
		)
	}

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
		condition: () async throws -> Bool
	) async throws {
		let deadline = ContinuousClock.now + timeout
		while try await !condition() {
			if ContinuousClock.now >= deadline { return }
			try await Task.sleep(for: .milliseconds(10))
		}
	}

	func testSignedOutIncomingOfferFromTrustedPeerRequiresManualApproval() async throws {
		let trustedPeer = makeSamplePeer(isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [trustedPeer])
		bridge.setSimulatedDownloadResult(
			DownloadedItemResult(
				itemId: "item-1", savedFileURL: URL(fileURLWithPath: "/tmp/Photo.jpg"), textContent: nil)
		)
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		bridge.emitIncomingOffer(makeSampleOffer())
		try await waitUntil {
			if case .packageReceived = receiveViewModel.screenState { return true }
			return false
		}

		guard case .packageReceived(let items) = receiveViewModel.screenState else {
			XCTFail(
				"Expected .packageReceived requiring manual approval while signed out, got \(receiveViewModel.screenState)"
			)
			return
		}
		XCTAssertEqual(items.count, 1)
		XCTAssertTrue(receiveViewModel.savedItems.isEmpty)
	}

	func testSignedInIncomingOfferFromTrustedPeerAutoDownloadsImmediately() async throws {
		let trustedPeer = makeSamplePeer(isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [trustedPeer])
		let downloadedURL = URL(fileURLWithPath: "/tmp/Photo.jpg")
		bridge.setSimulatedDownloadResult(
			DownloadedItemResult(itemId: "item-1", savedFileURL: downloadedURL, textContent: nil)
		)
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))
		bridge.emitIncomingOffer(makeSampleOffer())
		try await waitUntil { receiveViewModel.screenState == .completed }

		XCTAssertEqual(receiveViewModel.screenState, .completed)
		XCTAssertEqual(receiveViewModel.savedItems.count, 1)
		XCTAssertEqual(receiveViewModel.savedItems.first?.isDownloaded, true)
		XCTAssertEqual(receiveViewModel.savedItems.first?.localFileURL, downloadedURL)
	}

	func testSignedInIncomingOfferFromUntrustedOrMismatchedFingerprintRequiresManualApproval()
		async throws
	{
		let untrustedPeer = makeSamplePeer(
			id: "USER_UNTRUSTED", alias: "Bob", fingerprintChar: "1", isTrusted: false)
		let trustedPeer = makeSamplePeer(
			id: "USER_TRUSTED", alias: "Alice", fingerprintChar: "2", isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [untrustedPeer, trustedPeer])
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer { listenerTask.cancel() }

		try await Task.sleep(for: .milliseconds(80))

		bridge.emitIncomingOffer(
			makeSampleOffer(packageId: "pkg-untrusted", senderId: "USER_UNTRUSTED", fingerprintChar: "1"))
		try await waitUntil {
			if case .packageReceived = receiveViewModel.screenState { return true }
			return false
		}
		guard case .packageReceived = receiveViewModel.screenState else {
			XCTFail("Expected manual approval for untrusted peer")
			return
		}

		bridge.emitIncomingOffer(
			makeSampleOffer(
				packageId: "pkg-spoofed",
				senderId: "USER_TRUSTED",
				senderAlias: "Spoofed Alice",
				fingerprintChar: "9"
			))
		try await waitUntil {
			if case .packageReceived = receiveViewModel.screenState,
				receiveViewModel.senderAlias == "Spoofed Alice"
			{
				return true
			}
			return false
		}
		guard case .packageReceived = receiveViewModel.screenState else {
			XCTFail("Expected manual approval when fingerprint does not match trusted peer")
			return
		}
	}

	func testSignOutRevokesCloudTrustSessionAndPreventsSubsequentAutoDownload() async throws {
		let trustedPeer = makeSamplePeer(isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [trustedPeer])
		let account = AuthenticatedAccount(uid: "uid-alice", email: "alice@example.com")
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "secret123", account: account)
			],
			initialSession: .signedIn(account)
		)
		let accountStore = makeIsolatedStore(prefix: "airship.test.account") {
			bridge.getLocalDisplayAlias()
		}
		let userSettings = UserSettingsViewModel(
			accountStore: accountStore,
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authService,
			authService: authService
		)
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authService
		)
		let authObserver = Task { await receiveViewModel.startObservingAuthSession() }
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer {
			authObserver.cancel()
			listenerTask.cancel()
		}

		try await Task.sleep(for: .milliseconds(80))
		await userSettings.signOut()
		try await waitUntil { bridge.recordedRevokeCloudTrustCallCount() >= 1 }

		XCTAssertGreaterThanOrEqual(bridge.recordedRevokeCloudTrustCallCount(), 1)
		let peersAfterSignOut = try await bridge.listPeers()
		XCTAssertTrue(peersAfterSignOut.allSatisfy { !$0.isTrusted })

		bridge.emitIncomingOffer(makeSampleOffer())
		try await waitUntil {
			if case .packageReceived = receiveViewModel.screenState { return true }
			return false
		}
		guard case .packageReceived = receiveViewModel.screenState else {
			XCTFail("Expected manual approval after sign-out revoked trust")
			return
		}
	}

	func testAccountDeletionRevokesCloudTrustSession() async throws {
		let trustedPeer = makeSamplePeer(isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [trustedPeer])
		let account = AuthenticatedAccount(uid: "uid-alice", email: "alice@example.com")
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "secret123", account: account)
			],
			initialSession: .signedIn(account)
		)
		authService.setRequiresRecentLoginOnDelete(true)
		let accountStore = makeIsolatedStore(prefix: "airship.test.account") {
			bridge.getLocalDisplayAlias()
		}
		let userSettings = UserSettingsViewModel(
			accountStore: accountStore,
			identityPort: bridge,
			peerDirectoryPort: bridge,
			authSessionProvider: authService,
			authService: authService
		)

		await userSettings.deleteAccount(reauthenticationPassword: "secret123")

		XCTAssertTrue(userSettings.didDeleteAccount)
		XCTAssertGreaterThanOrEqual(bridge.recordedRevokeCloudTrustCallCount(), 1)
		let peersAfterDelete = try await bridge.listPeers()
		XCTAssertTrue(peersAfterDelete.allSatisfy { !$0.isTrusted })
	}

	func testExternalAuthSessionSignOutRevokesCloudTrustSessionViaReceiveObserver() async throws {
		let trustedPeer = makeSamplePeer(isTrusted: true)
		let bridge = MockCoreBridge(initialPeers: [trustedPeer])
		let account = AuthenticatedAccount(uid: "uid-alice", email: "alice@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let receiveViewModel = ReceiveViewModel(
			identityPort: bridge,
			peerDirectoryPort: bridge,
			packageReceiverPort: bridge,
			networkTransportPort: bridge,
			authSessionProvider: authProvider
		)
		let authObserver = Task { await receiveViewModel.startObservingAuthSession() }
		let listenerTask = Task { await receiveViewModel.startListeningForIncomingPackages() }
		defer {
			authObserver.cancel()
			listenerTask.cancel()
		}

		try await Task.sleep(for: .milliseconds(80))
		XCTAssertTrue(receiveViewModel.isAuthenticated)

		authProvider.updateSession(.signedOut)
		try await waitUntil {
			!receiveViewModel.isAuthenticated && bridge.recordedRevokeCloudTrustCallCount() >= 1
		}

		XCTAssertFalse(receiveViewModel.isAuthenticated)
		XCTAssertEqual(bridge.recordedRevokeCloudTrustCallCount(), 1)
		let peersAfterSignOut = try await bridge.listPeers()
		XCTAssertTrue(peersAfterSignOut.allSatisfy { !$0.isTrusted })

		bridge.emitIncomingOffer(makeSampleOffer())
		try await waitUntil {
			if case .packageReceived = receiveViewModel.screenState { return true }
			return false
		}
		guard case .packageReceived = receiveViewModel.screenState else {
			XCTFail("Expected manual approval after external sign-out")
			return
		}
	}
}
