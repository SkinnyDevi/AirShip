import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import AirShipCoreBridge
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import FeatureAuth
import AirShipTestSupport

// -----------------------------------------------------------------------------
// 1. Test Doubles for Pure Domain Use Case Tests
// -----------------------------------------------------------------------------

private actor UseCaseCallRecorder {
	private var events: [String] = []

	func record(_ event: String) {
		events.append(event)
	}

	func recordedEvents() -> [String] {
		events
	}
}

private final class RecordingDeviceSessionCoordinator: AccountDeviceSessionManaging,
	@unchecked Sendable
{
	private let recorder: UseCaseCallRecorder
	private let shouldFailDelete: Bool

	init(recorder: UseCaseCallRecorder, shouldFailDelete: Bool = false) {
		self.recorder = recorder
		self.shouldFailDelete = shouldFailDelete
	}

	func syncCurrentDeviceIfSignedIn() async {
		await recorder.record("device.sync")
	}

	func unregisterCurrentDeviceAndClear() async {
		await recorder.record("device.unregister")
	}

	func deleteAllAccountDevicesAndClear() async throws {
		await recorder.record("device.deleteAll")
		if shouldFailDelete {
			throw AirShipDomainError.storageFailure("device delete failed")
		}
	}
}

private final class RecordingTrustedContactsLifecycle: TrustedContactsAccountManaging,
	@unchecked Sendable
{
	private let recorder: UseCaseCallRecorder
	private let lock = NSLock()
	private var upsertedContacts: [TrustedContactRecord] = []

	init(recorder: UseCaseCallRecorder) {
		self.recorder = recorder
	}

	func syncUpsertContact(_ contact: TrustedContactRecord) async throws {
		await recorder.record("contacts.upsert:\(contact.peerIdentifier)")
		lock.withLock { upsertedContacts.append(contact) }
	}

	func syncDeleteContact(peerIdentifier: String) async throws {
		await recorder.record("contacts.delete:\(peerIdentifier)")
	}

	func revokeLocalSavedPeers() async {
		await recorder.record("contacts.revokeLocal")
	}

	func deleteAllContactsForAccount() async throws {
		await recorder.record("contacts.deleteAll")
	}

	func recordedUpserts() -> [TrustedContactRecord] {
		lock.withLock { upsertedContacts }
	}
}

private final class RecordingPeerDirectoryPort: PeerDirectoryPort, @unchecked Sendable {
	private let recorder: UseCaseCallRecorder
	private let delegate: FakePeerDirectoryPort
	private let failListPeers: Bool

	init(
		recorder: UseCaseCallRecorder,
		storedPeers: [Peer] = [],
		discoveredPeers: [Peer] = [],
		failListPeers: Bool = false
	) {
		self.recorder = recorder
		self.delegate = FakePeerDirectoryPort(
			storedPeers: storedPeers, discoveredPeers: discoveredPeers)
		self.failListPeers = failListPeers
	}

	var peersStream: AsyncStream<[Peer]> { delegate.peersStream }

	func listPeers() async throws -> [Peer] {
		if failListPeers {
			throw AirShipDomainError.storageFailure("listPeers failed")
		}
		return try await delegate.listPeers()
	}

	func listDiscoveredPeers() async throws -> [Peer] {
		try await delegate.listDiscoveredPeers()
	}

	func addPeer(_ peer: Peer) async throws {
		await recorder.record("peers.add:\(peer.id)")
		try await delegate.addPeer(peer)
	}

	func removePeer(id: String) async throws -> Bool {
		await recorder.record("peers.remove:\(id)")
		return try await delegate.removePeer(id: id)
	}

	func setPeerTrust(id: String, isTrusted: Bool) async throws {
		await recorder.record("peers.setTrust:\(id):\(isTrusted)")
		try await delegate.setPeerTrust(id: id, isTrusted: isTrusted)
	}

	func revokeCloudTrustSession() async throws {
		await recorder.record("peers.revokeCloudTrust")
		try await delegate.revokeCloudTrustSession()
	}
}

private final class RecordingAccountStore: UserAccountStoring, @unchecked Sendable {
	private let recorder: UseCaseCallRecorder
	private let lock = NSLock()
	private var profile: UserAccountProfile
	private let defaultProfile: UserAccountProfile

	init(
		recorder: UseCaseCallRecorder,
		initialProfile: UserAccountProfile = UserAccountProfile(
			username: "Alice",
			email: "alice@example.com",
			avatarEmoji: "😊"
		),
		defaultProfile: UserAccountProfile = UserAccountProfile(
			username: "AirShipPeer",
			email: "",
			avatarEmoji: "😊"
		)
	) {
		self.recorder = recorder
		self.profile = initialProfile
		self.defaultProfile = defaultProfile
	}

	func fetchCurrentProfile() async throws -> UserAccountProfile {
		lock.withLock { profile }
	}

	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		await recorder.record("account.updateUsername:\(updatedUsername)")
		return lock.withLock {
			profile = UserAccountProfile(
				username: updatedUsername,
				email: profile.email,
				avatarEmoji: profile.avatarEmoji
			)
			return profile
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		await recorder.record("account.updateEmoji:\(updatedEmoji)")
		return lock.withLock {
			profile = UserAccountProfile(
				username: profile.username,
				email: profile.email,
				avatarEmoji: updatedEmoji
			)
			return profile
		}
	}

	func deleteAccount() async throws {
		await recorder.record("account.delete")
		lock.withLock { profile = defaultProfile }
	}
}

private final class StubPeerDirectoryLookup: PeerDirectoryLookingUp, @unchecked Sendable {
	private let result: Result<PeerDirectoryEntry?, Error>

	init(result: Result<PeerDirectoryEntry?, Error>) {
		self.result = result
	}

	func lookupPeer(userNameId: String) async throws -> PeerDirectoryEntry? {
		try result.get()
	}
}

// -----------------------------------------------------------------------------
// 2. Pure Domain Use Case Unit Tests (TDD Red -> Green)
// -----------------------------------------------------------------------------

final class DomainUseCasesTests: XCTestCase {
	func testSignOutUseCaseUnregistersDeviceRevokesTrustAndSignsOutInOrder() async throws {
		let recorder = UseCaseCallRecorder()
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "Password1!", account: account)
			],
			initialSession: .signedIn(account)
		)
		let peerPort = RecordingPeerDirectoryPort(recorder: recorder)
		let deviceCoordinator = RecordingDeviceSessionCoordinator(recorder: recorder)
		let contactsManager = RecordingTrustedContactsLifecycle(recorder: recorder)

		let useCase = SignOutUseCase(
			peerDirectoryPort: peerPort,
			authService: authService,
			deviceSessionManager: deviceCoordinator,
			trustedContactsManager: contactsManager
		)

		try await useCase.execute()

		XCTAssertEqual(authService.currentSession(), .signedOut)
		let events = await recorder.recordedEvents()
		XCTAssertEqual(
			events,
			["device.unregister", "peers.revokeCloudTrust", "contacts.revokeLocal"]
		)
	}

	func testDeleteAccountUseCaseReauthenticatesDeletesCloudResourcesRevokesTrustAndResetsIdentity()
		async throws
	{
		let recorder = UseCaseCallRecorder()
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "Password1!", account: account)
			],
			initialSession: .signedIn(account)
		)
		authService.setRequiresRecentLoginOnDelete(true)
		let identityPort = FakeLocalIdentityPort(userNameId: "USER_ORIGINAL")
		let peerPort = RecordingPeerDirectoryPort(recorder: recorder)
		let accountStore = RecordingAccountStore(recorder: recorder)
		let deviceCoordinator = RecordingDeviceSessionCoordinator(recorder: recorder)
		let contactsManager = RecordingTrustedContactsLifecycle(recorder: recorder)

		let useCase = DeleteAccountUseCase(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			accountStore: accountStore,
			authService: authService,
			deviceSessionManager: deviceCoordinator,
			trustedContactsManager: contactsManager
		)

		let resetProfile = try await useCase.execute(reauthenticationPassword: "Password1!")

		XCTAssertEqual(resetProfile.username, "AirShipPeer")
		XCTAssertEqual(authService.currentSession(), .signedOut)
		XCTAssertNotEqual(identityPort.currentIdentity().userNameId, "USER_ORIGINAL")
		let events = await recorder.recordedEvents()
		XCTAssertEqual(
			events,
			[
				"contacts.deleteAll",
				"device.deleteAll",
				"peers.revokeCloudTrust",
				"account.delete",
			]
		)
	}

	func testDeleteAccountUseCaseFailsOnWrongPasswordWithoutMutatingResources() async throws {
		let recorder = UseCaseCallRecorder()
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authService = InMemoryAuthService(
			seededAccounts: [
				SeededAuthAccount(email: "alice@example.com", password: "Password1!", account: account)
			],
			initialSession: .signedIn(account)
		)
		let identityPort = FakeLocalIdentityPort(userNameId: "USER_ORIGINAL")
		let peerPort = RecordingPeerDirectoryPort(recorder: recorder)
		let accountStore = RecordingAccountStore(recorder: recorder)
		let deviceCoordinator = RecordingDeviceSessionCoordinator(recorder: recorder)
		let contactsManager = RecordingTrustedContactsLifecycle(recorder: recorder)

		let useCase = DeleteAccountUseCase(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			accountStore: accountStore,
			authService: authService,
			deviceSessionManager: deviceCoordinator,
			trustedContactsManager: contactsManager
		)

		do {
			_ = try await useCase.execute(reauthenticationPassword: "WrongPassword1!")
			XCTFail("Expected wrong password error")
		} catch {
			// Expected
		}

		let events = await recorder.recordedEvents()
		XCTAssertTrue(events.isEmpty)
		XCTAssertEqual(identityPort.currentIdentity().userNameId, "USER_ORIGINAL")
	}

	func testUpdateUserProfileUseCaseUpdatesStoreIdentityAndSyncsDeviceRegistry() async throws {
		let recorder = UseCaseCallRecorder()
		let identityPort = FakeLocalIdentityPort(
			displayAlias: "OldAlias",
			avatarEmoji: "😊",
			deviceName: "Old Phone"
		)
		let accountStore = RecordingAccountStore(recorder: recorder)
		let deviceCoordinator = RecordingDeviceSessionCoordinator(recorder: recorder)

		let useCase = UpdateUserProfileUseCase(
			accountStore: accountStore,
			identityPort: identityPort,
			deviceSessionManager: deviceCoordinator
		)

		let updatedAliasProfile = try await useCase.updateUsername("  NewAlias  ")
		XCTAssertEqual(updatedAliasProfile.username, "NewAlias")
		XCTAssertEqual(identityPort.currentIdentity().displayAlias, "NewAlias")

		let updatedEmojiProfile = try await useCase.updateAvatarEmoji("🚀")
		XCTAssertEqual(updatedEmojiProfile.avatarEmoji, "🚀")
		XCTAssertEqual(identityPort.currentIdentity().avatarEmoji, "🚀")

		let updatedDeviceName = try await useCase.updateDeviceName("Felix iPhone")
		XCTAssertEqual(updatedDeviceName, "Felix iPhone")
		XCTAssertEqual(identityPort.currentIdentity().deviceName, "Felix iPhone")

		let events = await recorder.recordedEvents()
		XCTAssertEqual(
			events,
			[
				"account.updateUsername:NewAlias",
				"device.sync",
				"account.updateEmoji:🚀",
				"device.sync",
				"device.sync",
			]
		)
	}

	func testResolveAndAddPeerUseCaseResolvesDirectoryReconcilesPersistsAndSyncs() async throws {
		let recorder = UseCaseCallRecorder()
		let identityPort = FakeLocalIdentityPort(userNameId: "USER_LOCAL")
		let peerPort = RecordingPeerDirectoryPort(recorder: recorder)
		let contactsManager = RecordingTrustedContactsLifecycle(recorder: recorder)
		let directoryEntry = PeerDirectoryEntry(
			ownerUid: "uid-bob",
			userNameId: "USER_BOB",
			displayAlias: "Bob",
			deviceName: "Bob's Mac",
			avatarEmoji: "🦊",
			fingerprintHex: String(repeating: "b", count: 64)
		)
		let lookup = StubPeerDirectoryLookup(result: .success(directoryEntry))

		let useCase = ResolveAndAddPeerUseCase(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			peerDirectoryLookup: lookup,
			trustedContactsCoordinator: contactsManager
		)

		let result = try await useCase.execute(identifier: "  USER_BOB  ", existingPeers: [])

		XCTAssertTrue(result.wasDirectoryResolved)
		XCTAssertEqual(result.contactRecord.peerIdentifier, "USER_BOB")
		XCTAssertEqual(result.contactRecord.displayAlias, "Bob")
		XCTAssertEqual(result.contactRecord.avatarEmoji, "🦊")
		XCTAssertEqual(result.contactRecord.linkedUid, "uid-bob")
		let stored = try await peerPort.listPeers()
		XCTAssertEqual(stored.first?.id, "USER_BOB")
		XCTAssertEqual(contactsManager.recordedUpserts().count, 1)
	}

	func testResolveAndAddPeerUseCaseRejectsLocalDeviceIdentifier() async {
		let recorder = UseCaseCallRecorder()
		let identityPort = FakeLocalIdentityPort(userNameId: "USER_SELF")
		let peerPort = RecordingPeerDirectoryPort(recorder: recorder)
		let useCase = ResolveAndAddPeerUseCase(
			identityPort: identityPort,
			peerDirectoryPort: peerPort
		)

		do {
			_ = try await useCase.execute(identifier: "user_self", existingPeers: [])
			XCTFail("Expected self-addition to fail")
		} catch {
			XCTAssertFalse(error.localizedDescription.isEmpty)
		}
	}

	func testEvaluateIncomingPackageUseCaseEnforcesAuthAndTrustedFingerprint() async {
		let trustedPeer = Peer(
			id: "USER_ALICE",
			displayAlias: "Alice",
			fingerprintHex: String(repeating: "a", count: 64),
			isTrusted: true
		)
		let untrustedPeer = Peer(
			id: "USER_BOB",
			displayAlias: "Bob",
			fingerprintHex: String(repeating: "b", count: 64),
			isTrusted: false
		)
		let offerFromAlice = IncomingPackageOffer(
			id: "pkg-1",
			senderIdentifier: "USER_ALICE",
			senderAlias: "Alice",
			senderFingerprintHex: String(repeating: "A", count: 64),
			items: []
		)
		let spoofedOffer = IncomingPackageOffer(
			id: "pkg-2",
			senderIdentifier: "USER_ALICE",
			senderAlias: "Alice",
			senderFingerprintHex: String(repeating: "9", count: 64),
			items: []
		)
		let offerFromBob = IncomingPackageOffer(
			id: "pkg-3",
			senderIdentifier: "USER_BOB",
			senderAlias: "Bob",
			senderFingerprintHex: String(repeating: "b", count: 64),
			items: []
		)

		let recorder = UseCaseCallRecorder()
		let peerPort = RecordingPeerDirectoryPort(
			recorder: recorder,
			storedPeers: [trustedPeer, untrustedPeer]
		)
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let useCase = EvaluateIncomingPackageUseCase(
			authSessionProvider: authProvider,
			peerDirectoryPort: peerPort
		)

		let signedOutDecision = await useCase.evaluate(offer: offerFromAlice)
		XCTAssertEqual(signedOutDecision, .requireManualApproval)

		let account = AuthenticatedAccount(uid: "uid-1", email: "me@example.com")
		authProvider.updateSession(.signedIn(account))

		let trustedDecision = await useCase.evaluate(offer: offerFromAlice)
		XCTAssertEqual(trustedDecision, .autoDownload)

		let spoofedDecision = await useCase.evaluate(offer: spoofedOffer)
		XCTAssertEqual(spoofedDecision, .requireManualApproval)

		let untrustedDecision = await useCase.evaluate(offer: offerFromBob)
		XCTAssertEqual(untrustedDecision, .requireManualApproval)
	}
}
