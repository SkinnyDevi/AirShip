import AirShipTestSupport
import Foundation
import XCTest

@testable import AirShipDomain

private final class StubAuthSessionValidator: AuthSessionValidating, @unchecked Sendable {
	private let lock = NSLock()
	private let authProvider: InMemoryAuthSessionProvider
	private var validationOutcomes: [Bool]
	private var validationCountValue = 0

	init(
		authProvider: InMemoryAuthSessionProvider,
		validationOutcomes: [Bool] = []
	) {
		self.authProvider = authProvider
		self.validationOutcomes = validationOutcomes
	}

	func setValidationOutcomes(_ outcomes: [Bool]) {
		lock.withLock {
			validationOutcomes = outcomes
		}
	}

	func validationCallCount() -> Int {
		lock.withLock { validationCountValue }
	}

	@discardableResult
	func validateCurrentSession() async -> AuthSessionState {
		let shouldRemainSignedIn = lock.withLock { () -> Bool in
			validationCountValue += 1
			if validationOutcomes.isEmpty {
				return true
			}
			if validationOutcomes.count == 1 {
				return validationOutcomes[0]
			}
			return validationOutcomes.removeFirst()
		}

		if !shouldRemainSignedIn {
			authProvider.updateSession(.signedOut)
			return .signedOut
		}

		return authProvider.currentSession()
	}
}

private final class StubAccountDocumentExistenceObserver: AccountDocumentExistenceObserving,
	@unchecked Sendable
{
	private let lock = NSLock()
	private var continuationsByUid: [String: [AsyncStream<RemoteUserDocumentState>.Continuation]] = [:]
	private var observedUids: [String] = []

	func observeAccountDocumentExistence(uid: String) -> AsyncStream<RemoteUserDocumentState> {
		AsyncStream { continuation in
			lock.withLock {
				observedUids.append(uid)
				continuationsByUid[uid, default: []].append(continuation)
			}
		}
	}

	func emit(_ state: RemoteUserDocumentState, forUid uid: String) {
		let continuations = lock.withLock { continuationsByUid[uid] ?? [] }
		for continuation in continuations {
			continuation.yield(state)
		}
	}

	func recordedObservedUids() -> [String] {
		lock.withLock { observedUids }
	}
}

private final class StubLocalIdentityPort: LocalIdentityPort, @unchecked Sendable {
	private let identity: LocalDeviceIdentity

	init(userNameId: String = "USER_TEST_DEVICE") {
		self.identity = LocalDeviceIdentity(
			userNameId: userNameId,
			displayAlias: "TestDevice",
			fingerprintHex: String(repeating: "a", count: 64),
			publicKeyBytes: Data([1, 2, 3, 4]),
			avatarEmoji: "🚀",
			deviceName: "Test iPhone"
		)
	}

	var identityStream: AsyncStream<LocalDeviceIdentity> {
		AsyncStream { $0.finish() }
	}

	func currentIdentity() -> LocalDeviceIdentity { identity }
	func updateAlias(_ alias: String) async throws {}
	func updateAvatarEmoji(_ emoji: String) async throws {}
	func updateDeviceName(_ deviceName: String) async throws {}
	func resetIdentity() async throws {}
}

private final class SpyDeviceRegistry: DeviceRegistrySyncing, @unchecked Sendable {
	private let lock = NSLock()
	private var registerCallCountValue = 0

	func registerOrUpdateCurrentDevice(_ record: RegisteredDeviceRecord) async throws {
		lock.withLock { registerCallCountValue += 1 }
	}

	func fetchAccountDevices() async throws -> [RegisteredDeviceRecord] {
		[]
	}

	func removeDevice(userNameId: String) async throws {}

	func deleteAllAccountDevices() async throws {}

	func registerCallCount() -> Int {
		lock.withLock { registerCallCountValue }
	}
}

final class AccountSessionValidationCoordinatorTests: XCTestCase {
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

	func testStartupValidationSignsOutWhenAccountWasDeletedRemotely() async throws {
		let account = AuthenticatedAccount(uid: "uid-1", email: "alice@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let validator = StubAuthSessionValidator(
			authProvider: authProvider,
			validationOutcomes: [false]
		)
		let coordinator = AccountSessionValidationCoordinator(
			authSessionProvider: authProvider,
			sessionValidator: validator,
			revalidationDelays: [.milliseconds(10)]
		)

		let task = Task { await coordinator.startObservingAuthSession() }
		defer { task.cancel() }

		try await waitUntil {
			authProvider.currentSession() == .signedOut && validator.validationCallCount() == 1
		}

		XCTAssertEqual(authProvider.currentSession(), .signedOut)
		XCTAssertEqual(validator.validationCallCount(), 1)
	}

	func testRemoteDocumentDeletionTriggersRetriesAndSignsOutOnceAuthDeletionCompletes()
		async throws
	{
		let account = AuthenticatedAccount(uid: "uid-shared", email: "shared@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		// First check (startup): valid.
		// Second check (immediately after Firestore doc deletion): still in-flight on other device (true).
		// Third check (retry): Auth user deleted (false) -> signs out.
		let validator = StubAuthSessionValidator(
			authProvider: authProvider,
			validationOutcomes: [true, true, false]
		)
		let docObserver = StubAccountDocumentExistenceObserver()
		let coordinator = AccountSessionValidationCoordinator(
			authSessionProvider: authProvider,
			sessionValidator: validator,
			accountDocumentObserver: docObserver,
			revalidationDelays: [.milliseconds(15), .milliseconds(25)]
		)

		let task = Task { await coordinator.startObservingAuthSession() }
		defer { task.cancel() }

		try await waitUntil { docObserver.recordedObservedUids() == ["uid-shared"] }
		XCTAssertEqual(docObserver.recordedObservedUids(), ["uid-shared"])
		XCTAssertEqual(authProvider.currentSession(), .signedIn(account))

		docObserver.emit(.exists, forUid: "uid-shared")
		try await Task.sleep(for: .milliseconds(50))
		XCTAssertEqual(authProvider.currentSession(), .signedIn(account))

		docObserver.emit(.missingFromServer, forUid: "uid-shared")
		try await waitUntil {
			authProvider.currentSession() == .signedOut && validator.validationCallCount() == 3
		}

		XCTAssertEqual(authProvider.currentSession(), .signedOut)
		XCTAssertEqual(validator.validationCallCount(), 3)
	}

	func testMissingDocumentBeforeBootstrapKeepsValidNewAccountSignedIn() async throws {
		let account = AuthenticatedAccount(uid: "uid-new", email: "new@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let validator = StubAuthSessionValidator(
			authProvider: authProvider,
			validationOutcomes: [true]
		)
		let docObserver = StubAccountDocumentExistenceObserver()
		let coordinator = AccountSessionValidationCoordinator(
			authSessionProvider: authProvider,
			sessionValidator: validator,
			accountDocumentObserver: docObserver,
			revalidationDelays: [.milliseconds(15), .milliseconds(25)]
		)

		let task = Task { await coordinator.startObservingAuthSession() }
		defer { task.cancel() }

		try await waitUntil { docObserver.recordedObservedUids() == ["uid-new"] }
		docObserver.emit(.missingFromServer, forUid: "uid-new")
		try await waitUntil { validator.validationCallCount() >= 2 }
		try await Task.sleep(for: .milliseconds(50))

		XCTAssertEqual(authProvider.currentSession(), .signedIn(account))
		XCTAssertEqual(validator.validationCallCount(), 2)
	}

	func testAccessDeniedOnAccountDocumentTriggersValidationAndSignsOut() async throws {
		let account = AuthenticatedAccount(uid: "uid-revoked", email: "revoked@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let validator = StubAuthSessionValidator(
			authProvider: authProvider,
			validationOutcomes: [true, false]
		)
		let docObserver = StubAccountDocumentExistenceObserver()
		let coordinator = AccountSessionValidationCoordinator(
			authSessionProvider: authProvider,
			sessionValidator: validator,
			accountDocumentObserver: docObserver,
			revalidationDelays: [.milliseconds(15)]
		)

		let task = Task { await coordinator.startObservingAuthSession() }
		defer { task.cancel() }

		try await waitUntil { docObserver.recordedObservedUids() == ["uid-revoked"] }
		docObserver.emit(.accessDenied, forUid: "uid-revoked")
		try await waitUntil {
			authProvider.currentSession() == .signedOut && validator.validationCallCount() == 2
		}

		XCTAssertEqual(authProvider.currentSession(), .signedOut)
		XCTAssertEqual(validator.validationCallCount(), 2)
	}

	func testDeviceRegistryCoordinatorSkipsRegistrationWhenSessionValidationSignsOut()
		async throws
	{
		let account = AuthenticatedAccount(uid: "uid-deleted", email: "deleted@example.com")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedIn(account))
		let validator = StubAuthSessionValidator(
			authProvider: authProvider,
			validationOutcomes: [false]
		)
		let identityPort = StubLocalIdentityPort()
		let spyRegistry = SpyDeviceRegistry()
		let deviceCoordinator = AccountDeviceRegistryCoordinator(
			identityPort: identityPort,
			authSessionProvider: authProvider,
			authSessionValidator: validator,
			deviceRegistry: spyRegistry
		)

		await deviceCoordinator.syncCurrentDeviceIfSignedIn()

		XCTAssertEqual(authProvider.currentSession(), .signedOut)
		XCTAssertEqual(spyRegistry.registerCallCount(), 0)
		XCTAssertTrue(deviceCoordinator.currentOwnDeviceIds().isEmpty)
	}
}
