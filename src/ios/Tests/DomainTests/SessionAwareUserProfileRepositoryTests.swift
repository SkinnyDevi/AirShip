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

private final class StubUserProfileStore: UserProfilePort, @unchecked Sendable {
	private let lock = NSLock()
	private var profile: UserAccountProfile
	private let defaultProfile: UserAccountProfile
	private var deleteCount = 0

	init(
		initialProfile: UserAccountProfile,
		defaultProfile: UserAccountProfile
	) {
		self.profile = initialProfile
		self.defaultProfile = defaultProfile
	}

	func fetchCurrentProfile() async throws -> UserAccountProfile {
		lock.withLock { profile }
	}

	func updateUsername(_ updatedUsername: String) async throws -> UserAccountProfile {
		lock.withLock {
			profile = UserAccountProfile(
				username: updatedUsername,
				email: profile.email,
				avatarEmoji: profile.avatarEmoji
			)
			return profile
		}
	}

	func updateAvatarEmoji(_ updatedEmoji: String) async throws -> UserAccountProfile {
		lock.withLock {
			profile = UserAccountProfile(
				username: profile.username,
				email: profile.email,
				avatarEmoji: updatedEmoji
			)
			return profile
		}
	}

	func deleteAccount() async throws {
		lock.withLock {
			deleteCount += 1
			profile = defaultProfile
		}
	}

	func recordedDeleteCount() -> Int {
		lock.withLock { deleteCount }
	}
}

final class SessionAwareUserProfileRepositoryTests: XCTestCase {
	func testRepositoryComposesLocalAndCloudStoresBehindUserProfilePort() async throws {
		let localDefault = UserAccountProfile(username: "LocalDefault", email: "", avatarEmoji: "😊")
		let cloudDefault = UserAccountProfile(username: "CloudDefault", email: "", avatarEmoji: "😊")
		let localStore = StubUserProfileStore(
			initialProfile: localDefault, defaultProfile: localDefault)
		let cloudStore = StubUserProfileStore(
			initialProfile: cloudDefault, defaultProfile: cloudDefault)
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)

		let repository: any UserProfilePort = SessionAwareUserProfileRepository(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)

		_ = try await repository.updateUsername("GuestAlias")
		_ = try await repository.updateAvatarEmoji("🦊")

		let cloudWhileSignedOut = try await cloudStore.fetchCurrentProfile()
		XCTAssertEqual(cloudWhileSignedOut.username, "CloudDefault")

		let account = AuthenticatedAccount(uid: "uid-1", email: "user@example.com")
		authProvider.updateSession(.signedIn(account))

		_ = try await repository.updateUsername("CloudAlias")
		_ = try await repository.updateAvatarEmoji("🚀")

		let cloudProfile = try await cloudStore.fetchCurrentProfile()
		let mirroredLocal = try await localStore.fetchCurrentProfile()
		XCTAssertEqual(cloudProfile.username, "CloudAlias")
		XCTAssertEqual(cloudProfile.avatarEmoji, "🚀")
		XCTAssertEqual(mirroredLocal.username, "CloudAlias")
		XCTAssertEqual(mirroredLocal.avatarEmoji, "🚀")

		try await repository.deleteAccount()
		XCTAssertEqual(cloudStore.recordedDeleteCount(), 1)
		XCTAssertEqual(localStore.recordedDeleteCount(), 1)
	}
}
