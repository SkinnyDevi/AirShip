import Foundation
import XCTest

@testable import AirShipKit

// -----------------------------------------------------------------------------
// 1. Test Fixtures & Constants
// -----------------------------------------------------------------------------

private enum UserSettingsTestFixtures {
	static let initialUsername = "AliceDevice"
	static let initialEmail = "alice@example.com"
	static let initialEmoji = "😊"
	static let defaultUsername = "AirShipPeer"
	static let updatedUsername = "BobLaptop"
	static let updatedEmoji = "🚀"
	static let simulatedFailureReason = "Simulated account storage error"
}

// -----------------------------------------------------------------------------
// 2. Test Doubles (In-Memory Fakes & Recorders)
// -----------------------------------------------------------------------------

private final class InMemoryUserAccountStore: UserAccountStoring, @unchecked Sendable {
	private let lock = NSLock()
	private let defaultProfile: UserAccountProfile
	private var storedProfile: UserAccountProfile
	private var configuredError: Error?
	private var deleteAccountCallCount = 0

	init(
		initialProfile: UserAccountProfile = UserAccountProfile(
			username: UserSettingsTestFixtures.initialUsername,
			email: UserSettingsTestFixtures.initialEmail,
			avatarEmoji: UserSettingsTestFixtures.initialEmoji
		),
		defaultProfile: UserAccountProfile = UserAccountProfile(
			username: UserSettingsTestFixtures.defaultUsername,
			email: "",
			avatarEmoji: UserAccountDefaults.defaultAvatarEmoji
		)
	) {
		self.storedProfile = initialProfile
		self.defaultProfile = defaultProfile
	}

	func fetchCurrentProfile() async throws -> UserAccountProfile {
		try throwIfConfiguredError()
		return lock.withLock { storedProfile }
	}

	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		try throwIfConfiguredError()
		let validated = try validateAccountUsername(updatedUsername).get()
		return lock.withLock {
			storedProfile = UserAccountProfile(
				username: validated,
				email: storedProfile.email,
				avatarEmoji: storedProfile.avatarEmoji
			)
			return storedProfile
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		try throwIfConfiguredError()
		let validated = try validateAvatarEmoji(updatedEmoji).get()
		return lock.withLock {
			storedProfile = UserAccountProfile(
				username: storedProfile.username,
				email: storedProfile.email,
				avatarEmoji: validated
			)
			return storedProfile
		}
	}

	func deleteAccount() async throws {
		try throwIfConfiguredError()
		lock.withLock {
			deleteAccountCallCount += 1
			storedProfile = defaultProfile
		}
	}

	func setConfiguredError(_ error: Error?) {
		lock.withLock { configuredError = error }
	}

	func recordedDeleteCallCount() -> Int {
		lock.withLock { deleteAccountCallCount }
	}

	private func throwIfConfiguredError() throws {
		let pendingError = lock.withLock { configuredError }
		if let pendingError {
			throw pendingError
		}
	}
}

private final class FakeLocalIdentitySynchronizer: LocalIdentitySynchronizing, @unchecked Sendable {
	private let lock = NSLock()
	private var deviceAlias: String
	private var avatarEmoji: String
	private var deviceName: String
	private var syncedAliases: [String] = []
	private var syncedEmojis: [String] = []
	private var syncedDeviceNames: [String] = []
	private var resetIdentityCallCount = 0
	private var configuredSyncError: Error?

	init(
		initialAlias: String = UserSettingsTestFixtures.defaultUsername,
		initialEmoji: String = UserAccountDefaults.defaultAvatarEmoji,
		initialDeviceName: String = "iPhone"
	) {
		self.deviceAlias = initialAlias
		self.avatarEmoji = initialEmoji
		self.deviceName = initialDeviceName
	}

	func currentDeviceAlias() -> String {
		lock.withLock { deviceAlias }
	}

	func currentAvatarEmoji() -> String {
		lock.withLock { avatarEmoji }
	}

	func currentDeviceName() -> String {
		lock.withLock { deviceName }
	}

	func syncDeviceAlias(_ updatedAlias: String) async throws {
		let pendingError = lock.withLock { configuredSyncError }
		if let pendingError {
			throw pendingError
		}
		lock.withLock {
			deviceAlias = updatedAlias
			syncedAliases.append(updatedAlias)
		}
	}

	func syncAvatarEmoji(_ updatedEmoji: String) async throws {
		let pendingError = lock.withLock { configuredSyncError }
		if let pendingError {
			throw pendingError
		}
		lock.withLock {
			avatarEmoji = updatedEmoji
			syncedEmojis.append(updatedEmoji)
		}
	}

	func syncDeviceName(_ updatedDeviceName: String) async throws {
		let pendingError = lock.withLock { configuredSyncError }
		if let pendingError {
			throw pendingError
		}
		lock.withLock {
			deviceName = updatedDeviceName
			syncedDeviceNames.append(updatedDeviceName)
		}
	}

	func resetDeviceIdentity() async throws {
		let pendingError = lock.withLock { configuredSyncError }
		if let pendingError {
			throw pendingError
		}
		lock.withLock {
			resetIdentityCallCount += 1
			deviceAlias = UserSettingsTestFixtures.defaultUsername
			avatarEmoji = UserAccountDefaults.defaultAvatarEmoji
		}
	}

	func recordedSyncedAliases() -> [String] {
		lock.withLock { syncedAliases }
	}

	func recordedSyncedEmojis() -> [String] {
		lock.withLock { syncedEmojis }
	}

	func recordedSyncedDeviceNames() -> [String] {
		lock.withLock { syncedDeviceNames }
	}

	func recordedResetCallCount() -> Int {
		lock.withLock { resetIdentityCallCount }
	}
}

@MainActor
private final class CallbackInvocationRecorder {
	private(set) var recordedProfiles: [UserAccountProfile] = []
	private(set) var recordedDeviceNames: [String] = []
	private(set) var identityChangeCount = 0

	func recordProfile(_ profile: UserAccountProfile) {
		recordedProfiles.append(profile)
	}

	func recordDeviceName(_ deviceName: String) {
		recordedDeviceNames.append(deviceName)
	}

	func recordIdentityChange() {
		identityChangeCount += 1
	}
}

// -----------------------------------------------------------------------------
// 3. Pure Validator Unit Tests
// -----------------------------------------------------------------------------

final class UserAccountValidatorTests: XCTestCase {
	func testValidateAccountUsernameAcceptsTrimmedValidNames() throws {
		let trimmed = try validateAccountUsername("  Alice Mac  ").get()
		XCTAssertEqual(trimmed, "Alice Mac")

		let twoCharacters = try validateAccountUsername("Al").get()
		XCTAssertEqual(twoCharacters, "Al")

		let exactLimit = String(repeating: "A", count: UserAccountDefaults.maximumUsernameLength)
		let maxLengthResult = try validateAccountUsername(exactLimit).get()
		XCTAssertEqual(maxLengthResult, exactLimit)
	}

	func testValidateAccountUsernameRejectsEmptyTooShortAndTooLong() {
		XCTAssertEqual(validateAccountUsername(""), .failure(.emptyUsername))
		XCTAssertEqual(validateAccountUsername("   \n\t "), .failure(.emptyUsername))
		XCTAssertEqual(
			validateAccountUsername("A"),
			.failure(.usernameTooShort(minimumLength: UserAccountDefaults.minimumUsernameLength))
		)
		let oversizedName = String(repeating: "X", count: UserAccountDefaults.maximumUsernameLength + 1)
		XCTAssertEqual(
			validateAccountUsername(oversizedName),
			.failure(.usernameTooLong(maximumLength: UserAccountDefaults.maximumUsernameLength))
		)
	}

	func testValidateAccountEmailNormalizesValidAddresses() throws {
		let normalized = try validateAccountEmail("  Alice.Dev@Example.COM \n").get()
		XCTAssertEqual(normalized, "alice.dev@example.com")

		let subdomainEmail = try validateAccountEmail("bob+airship@mail.sub.org").get()
		XCTAssertEqual(subdomainEmail, "bob+airship@mail.sub.org")
	}

	func testValidateAccountEmailRejectsInvalidFormats() {
		XCTAssertEqual(validateAccountEmail(""), .failure(.emptyEmail))
		XCTAssertEqual(validateAccountEmail("   \t"), .failure(.emptyEmail))

		let malformedAddresses = [
			"alice.example.com",
			"@example.com",
			"alice@",
			"alice@localhost",
			"alice user@example.com",
			"alice@@example.com",
			"alice@example.",
		]
		for invalidAddress in malformedAddresses {
			XCTAssertEqual(
				validateAccountEmail(invalidAddress),
				.failure(.invalidEmailFormat),
				"Expected invalidEmailFormat for \(invalidAddress)"
			)
		}
	}

	func testValidateAvatarEmojiAcceptsSingleStandardAndCompoundEmojis() throws {
		let compoundEmojis = ["😊", "🚀", "👨‍🚀", "👋🏽", "🇪🇸"]
		for candidate in compoundEmojis {
			XCTAssertEqual(try validateAvatarEmoji(candidate).get(), candidate)
		}
		XCTAssertTrue(
			UserAccountDefaults.curatedAvatarEmojis.contains(UserAccountDefaults.defaultAvatarEmoji)
		)
		for curatedEmoji in UserAccountDefaults.curatedAvatarEmojis {
			XCTAssertEqual(try validateAvatarEmoji(curatedEmoji).get(), curatedEmoji)
		}
	}

	func testValidateAvatarEmojiRejectsTextDigitsAndMultipleEmojis() {
		let invalidCandidates = ["", "   ", "A", "5", "#", "😊🚀", "hi😊"]
		for candidate in invalidCandidates {
			XCTAssertEqual(
				validateAvatarEmoji(candidate),
				.failure(.invalidAvatarEmoji),
				"Expected invalidAvatarEmoji for \(candidate)"
			)
		}
	}
}

// -----------------------------------------------------------------------------
// 4. LocalUserAccountStore Persistence Tests
// -----------------------------------------------------------------------------

final class LocalUserAccountStoreTests: XCTestCase {
	private func makeIsolatedStore(
		defaultUsername: String = UserSettingsTestFixtures.defaultUsername
	) -> (store: LocalUserAccountStore, suiteName: String) {
		let suiteName = "com.skdvcsm.airship.tests.userAccount.\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults().removePersistentDomain(forName: suiteName)
		}
		let store = LocalUserAccountStore(
			suiteName: suiteName,
			defaultUsernameProvider: { defaultUsername }
		)
		return (store, suiteName)
	}

	func testFetchCurrentProfileReturnsDefaultsWhenEmpty() async throws {
		let (store, _) = makeIsolatedStore(defaultUsername: "DefaultDevice")
		let profile = try await store.fetchCurrentProfile()

		XCTAssertEqual(profile.username, "DefaultDevice")
		XCTAssertEqual(profile.email, "")
		XCTAssertEqual(profile.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
	}

	func testUpdatesPersistAcrossStoreInstances() async throws {
		let (firstStore, suiteName) = makeIsolatedStore()
		_ = try await firstStore.updateUsername("  \(UserSettingsTestFixtures.updatedUsername)  ")
		_ = try await firstStore.updateAvatarEmoji(UserSettingsTestFixtures.updatedEmoji)

		let reloadedStore = LocalUserAccountStore(
			suiteName: suiteName,
			defaultUsernameProvider: { UserSettingsTestFixtures.defaultUsername }
		)
		let reloadedProfile = try await reloadedStore.fetchCurrentProfile()

		XCTAssertEqual(reloadedProfile.username, UserSettingsTestFixtures.updatedUsername)
		XCTAssertEqual(reloadedProfile.email, "")
		XCTAssertEqual(reloadedProfile.avatarEmoji, UserSettingsTestFixtures.updatedEmoji)
	}

	func testInvalidUpdatesThrowValidationErrorsWithoutOverwriting() async throws {
		let (store, _) = makeIsolatedStore()
		_ = try await store.updateUsername("ValidName")
		_ = try await store.updateAvatarEmoji("🦊")

		await assertThrowsValidationError(.emptyUsername) {
			_ = try await store.updateUsername("  ")
		}
		await assertThrowsValidationError(.invalidAvatarEmoji) {
			_ = try await store.updateAvatarEmoji("abc")
		}

		let preserved = try await store.fetchCurrentProfile()
		XCTAssertEqual(
			preserved, UserAccountProfile(username: "ValidName", email: "", avatarEmoji: "🦊"))
	}

	func testDeleteAccountClearsPersistedValuesAndRestoresDefaults() async throws {
		let (store, _) = makeIsolatedStore(defaultUsername: "FreshIdentity")
		_ = try await store.updateUsername("CustomUser")
		_ = try await store.updateAvatarEmoji("🛸")

		try await store.deleteAccount()
		let resetProfile = try await store.fetchCurrentProfile()

		XCTAssertEqual(resetProfile.username, "FreshIdentity")
		XCTAssertEqual(resetProfile.email, "")
		XCTAssertEqual(resetProfile.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
	}

	private func assertThrowsValidationError(
		_ expectedError: UserAccountValidationError,
		operation: () async throws -> Void
	) async {
		do {
			try await operation()
			XCTFail("Expected validation error \(expectedError)")
		} catch let validationError as UserAccountValidationError {
			XCTAssertEqual(validationError, expectedError)
		} catch {
			XCTFail("Unexpected error type: \(error)")
		}
	}
}

// -----------------------------------------------------------------------------
// 5. UserSettingsViewModel State & Interaction Tests
// -----------------------------------------------------------------------------

@MainActor
final class UserSettingsViewModelTests: XCTestCase {
	private func makeSystemUnderTest(
		store: InMemoryUserAccountStore = InMemoryUserAccountStore(),
		synchronizer: FakeLocalIdentitySynchronizer = FakeLocalIdentitySynchronizer(),
		recorder: CallbackInvocationRecorder = CallbackInvocationRecorder(),
		authSessionProvider: InMemoryAuthSessionProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(
				AuthenticatedAccount(uid: "test-uid", email: UserSettingsTestFixtures.initialEmail)
			)
		)
	) -> (
		viewModel: UserSettingsViewModel,
		store: InMemoryUserAccountStore,
		synchronizer: FakeLocalIdentitySynchronizer,
		recorder: CallbackInvocationRecorder
	) {
		let viewModel = UserSettingsViewModel(
			accountStore: store,
			identitySynchronizer: synchronizer,
			authSessionProvider: authSessionProvider,
			onProfileChanged: { updatedProfile in
				recorder.recordProfile(updatedProfile)
			},
			onDeviceNameChanged: { updatedDeviceName in
				recorder.recordDeviceName(updatedDeviceName)
			},
			onIdentityChanged: {
				recorder.recordIdentityChange()
			}
		)
		return (viewModel, store, synchronizer, recorder)
	}

	func testLoadProfilePopulatesProfileAndDrafts() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		XCTAssertEqual(context.viewModel.profile.username, UserSettingsTestFixtures.initialUsername)
		XCTAssertEqual(context.viewModel.profile.email, UserSettingsTestFixtures.initialEmail)
		XCTAssertEqual(context.viewModel.profile.avatarEmoji, UserSettingsTestFixtures.initialEmoji)
		XCTAssertEqual(context.viewModel.usernameDraft, UserSettingsTestFixtures.initialUsername)
		XCTAssertEqual(context.viewModel.activeAccountEmail, UserSettingsTestFixtures.initialEmail)
		XCTAssertEqual(context.recorder.recordedProfiles.last, context.viewModel.profile)
	}

	func testSaveUsernameUpdatesProfileSyncsAliasAndNotifiesCallbacks() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		context.viewModel.usernameDraft = "  \(UserSettingsTestFixtures.updatedUsername)  "
		await context.viewModel.saveUsername()

		XCTAssertEqual(context.viewModel.profile.username, UserSettingsTestFixtures.updatedUsername)
		XCTAssertEqual(context.viewModel.usernameDraft, UserSettingsTestFixtures.updatedUsername)
		XCTAssertEqual(
			context.synchronizer.recordedSyncedAliases(), [UserSettingsTestFixtures.updatedUsername])
		XCTAssertNotNil(context.viewModel.statusMessage)
		XCTAssertNil(context.viewModel.errorMessage)
		XCTAssertEqual(context.recorder.identityChangeCount, 1)
		XCTAssertEqual(
			context.recorder.recordedProfiles.last?.username, UserSettingsTestFixtures.updatedUsername)
	}

	func testSaveUsernameInvalidInputReportsValidationErrorWithoutPersisting() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		context.viewModel.usernameDraft = "A"
		await context.viewModel.saveUsername()

		XCTAssertEqual(context.viewModel.profile.username, UserSettingsTestFixtures.initialUsername)
		XCTAssertTrue(context.synchronizer.recordedSyncedAliases().isEmpty)
		XCTAssertEqual(
			context.viewModel.errorMessage,
			UserAccountValidationError.usernameTooShort(
				minimumLength: UserAccountDefaults.minimumUsernameLength
			).errorDescription
		)
		XCTAssertNil(context.viewModel.statusMessage)
		XCTAssertEqual(context.recorder.identityChangeCount, 0)
	}

	func testSelectAvatarEmojiUpdatesProfileAndRejectsInvalidInput() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		await context.viewModel.selectAvatarEmoji(UserSettingsTestFixtures.updatedEmoji)
		XCTAssertEqual(context.viewModel.profile.avatarEmoji, UserSettingsTestFixtures.updatedEmoji)
		XCTAssertEqual(
			context.recorder.recordedProfiles.last?.avatarEmoji, UserSettingsTestFixtures.updatedEmoji)
		XCTAssertEqual(
			context.synchronizer.recordedSyncedEmojis().last, UserSettingsTestFixtures.updatedEmoji)
		XCTAssertNil(context.viewModel.errorMessage)

		await context.viewModel.selectAvatarEmoji("not-an-emoji")
		XCTAssertEqual(context.viewModel.profile.avatarEmoji, UserSettingsTestFixtures.updatedEmoji)
		XCTAssertEqual(
			context.viewModel.errorMessage,
			UserAccountValidationError.invalidAvatarEmoji.errorDescription
		)
	}

	func testDeleteAccountClearsProfileResetsIdentityAndSetsDeletedState() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		await context.viewModel.deleteAccount()

		XCTAssertEqual(context.store.recordedDeleteCallCount(), 1)
		XCTAssertEqual(context.synchronizer.recordedResetCallCount(), 1)
		XCTAssertEqual(context.viewModel.profile.username, UserSettingsTestFixtures.defaultUsername)
		XCTAssertEqual(context.viewModel.profile.email, "")
		XCTAssertEqual(context.viewModel.profile.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
		XCTAssertTrue(context.viewModel.didDeleteAccount)
		XCTAssertNotNil(context.viewModel.statusMessage)
		XCTAssertEqual(context.recorder.identityChangeCount, 1)
	}

	func testStoreFailureSurfacesErrorAndPreservesState() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()
		context.store.setConfiguredError(
			UserAccountStorageError.accountDeletionFailed(UserSettingsTestFixtures.simulatedFailureReason)
		)

		await context.viewModel.deleteAccount()

		XCTAssertFalse(context.viewModel.didDeleteAccount)
		XCTAssertFalse(context.viewModel.isSaving)
		XCTAssertEqual(
			context.viewModel.errorMessage,
			UserAccountStorageError.accountDeletionFailed(UserSettingsTestFixtures.simulatedFailureReason)
				.errorDescription
		)
	}

	func testDismissFeedbackClearsStatusAndErrorMessages() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()

		context.viewModel.usernameDraft = UserSettingsTestFixtures.updatedUsername
		await context.viewModel.saveUsername()
		XCTAssertNotNil(context.viewModel.statusMessage)

		context.viewModel.usernameDraft = "A"
		await context.viewModel.saveUsername()
		XCTAssertNotNil(context.viewModel.errorMessage)

		context.viewModel.dismissFeedback()
		XCTAssertNil(context.viewModel.statusMessage)
		XCTAssertNil(context.viewModel.errorMessage)
	}

	func testSaveDeviceNameUpdatesLocalDeviceWithoutClobberingUsernameAndValidatesInput() async {
		let context = makeSystemUnderTest()
		await context.viewModel.loadProfile()
		XCTAssertEqual(context.viewModel.deviceName, "iPhone")
		XCTAssertEqual(context.viewModel.deviceNameDraft, "iPhone")

		context.viewModel.deviceNameDraft = "   "
		await context.viewModel.saveDeviceName()
		XCTAssertEqual(
			context.viewModel.errorMessage,
			UserAccountValidationError.emptyDeviceName.errorDescription
		)
		XCTAssertEqual(context.viewModel.deviceName, "iPhone")

		context.viewModel.deviceNameDraft = String(repeating: "a", count: 65)
		await context.viewModel.saveDeviceName()
		XCTAssertEqual(
			context.viewModel.errorMessage,
			UserAccountValidationError.deviceNameTooLong(maximumBytes: 64).errorDescription
		)

		context.viewModel.deviceNameDraft = "  Felix's iPhone 16  "
		await context.viewModel.saveDeviceName()
		XCTAssertNil(context.viewModel.errorMessage)
		XCTAssertEqual(
			context.viewModel.statusMessage,
			UserSettingsDisplayCopy.deviceNameUpdatedMessage
		)
		XCTAssertEqual(context.viewModel.deviceName, "Felix's iPhone 16")
		XCTAssertEqual(context.viewModel.deviceNameDraft, "Felix's iPhone 16")
		XCTAssertEqual(context.synchronizer.recordedSyncedDeviceNames(), ["Felix's iPhone 16"])
		XCTAssertEqual(context.recorder.recordedDeviceNames, ["Felix's iPhone 16"])
		XCTAssertEqual(context.recorder.identityChangeCount, 1)

		// Updating account username must not overwrite the physical deviceName.
		context.viewModel.usernameDraft = UserSettingsTestFixtures.updatedUsername
		await context.viewModel.saveUsername()
		XCTAssertEqual(context.viewModel.profile.username, UserSettingsTestFixtures.updatedUsername)
		XCTAssertEqual(context.viewModel.deviceName, "Felix's iPhone 16")
	}
}

// -----------------------------------------------------------------------------
// 6. Root SettingsViewModel Profile Synchronization Tests
// -----------------------------------------------------------------------------

@MainActor
final class SettingsViewModelProfileSyncTests: XCTestCase {
	func testSettingsViewModelLoadsAndSynchronizesChildProfileUpdates() async {
		let bridge = MockCoreBridge()
		let store = InMemoryUserAccountStore()
		let recorder = CallbackInvocationRecorder()
		let settingsViewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: store,
			onIdentityChanged: { recorder.recordIdentityChange() }
		)

		await settingsViewModel.loadUserProfile()
		XCTAssertEqual(settingsViewModel.displayUsername, UserSettingsTestFixtures.initialUsername)
		XCTAssertEqual(settingsViewModel.avatarEmoji, UserSettingsTestFixtures.initialEmoji)

		settingsViewModel.userSettingsViewModel.usernameDraft = UserSettingsTestFixtures.updatedUsername
		await settingsViewModel.userSettingsViewModel.saveUsername()
		await settingsViewModel.userSettingsViewModel.selectAvatarEmoji(
			UserSettingsTestFixtures.updatedEmoji)

		XCTAssertEqual(settingsViewModel.displayUsername, UserSettingsTestFixtures.updatedUsername)
		XCTAssertEqual(settingsViewModel.avatarEmoji, UserSettingsTestFixtures.updatedEmoji)
		XCTAssertEqual(bridge.getLocalDisplayAlias(), UserSettingsTestFixtures.updatedUsername)
		XCTAssertEqual(bridge.getLocalAvatarEmoji(), UserSettingsTestFixtures.updatedEmoji)
		XCTAssertEqual(recorder.identityChangeCount, 1)
	}

	func testSettingsViewModelSynchronizesAccountDeletion() async {
		let bridge = MockCoreBridge()
		let store = InMemoryUserAccountStore()
		let recorder = CallbackInvocationRecorder()
		let authProvider = InMemoryAuthSessionProvider(
			initialSession: .signedIn(
				AuthenticatedAccount(uid: "test-uid", email: UserSettingsTestFixtures.initialEmail)
			)
		)
		let settingsViewModel = SettingsViewModel(
			identityPort: bridge,
			networkTransportPort: bridge,
			peerDirectoryPort: bridge,
			accountStore: store,
			authSessionProvider: authProvider,
			onIdentityChanged: { recorder.recordIdentityChange() }
		)

		await settingsViewModel.loadUserProfile()
		await settingsViewModel.userSettingsViewModel.deleteAccount()

		XCTAssertEqual(settingsViewModel.displayUsername, UserSettingsTestFixtures.defaultUsername)
		XCTAssertEqual(settingsViewModel.avatarEmoji, UserAccountDefaults.defaultAvatarEmoji)
		XCTAssertEqual(recorder.identityChangeCount, 1)
	}
}

// -----------------------------------------------------------------------------
// 7. App Version Formatting Tests
// -----------------------------------------------------------------------------

final class AppVersionFormattingTests: XCTestCase {
	func testFormatsVersionWithShortVersionAndBuildNumber() {
		let infoDictionary: [String: Any] = [
			"CFBundleShortVersionString": " 1.2.3 ",
			"CFBundleVersion": " 42 ",
		]

		let formatted = formattedAppVersionDescription(from: infoDictionary)
		XCTAssertEqual(formatted, "AirShip v1.2.3 (42)")
	}

	func testFormatsVersionWithoutBuildNumberWhenMissingOrBlank() {
		let infoWithoutBuild: [String: Any] = [
			"CFBundleShortVersionString": "2.0.0",
			"CFBundleVersion": "   ",
		]

		let formatted = formattedAppVersionDescription(from: infoWithoutBuild)
		XCTAssertEqual(formatted, "AirShip v2.0.0")
	}

	func testFormatsFallbackVersionWhenInfoDictionaryMissing() {
		XCTAssertEqual(formattedAppVersionDescription(from: nil), "AirShip v1.0.0")
		XCTAssertEqual(formattedAppVersionDescription(from: [:]), "AirShip v1.0.0")
	}
}
