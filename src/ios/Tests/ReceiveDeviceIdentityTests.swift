import Foundation
import XCTest

@testable import AirShipKit

private struct FailingUserAccountReader: UserAccountReading {
	func fetchCurrentProfile() async throws -> UserAccountProfile {
		throw UserAccountStorageError.persistenceFailed("Offline")
	}
}

@MainActor
final class ReceiveDeviceIdentityTests: XCTestCase {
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

	func testFormattedLocalDeviceStatusLabelMatchesRequiredCopy() {
		XCTAssertEqual(
			formattedLocalDeviceStatusLabel(username: "FelixPhone"),
			"Your device: FelixPhone"
		)
	}

	func testReceiveViewModelTracksLocalAndCloudUsernameAcrossAuthTransitions() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "DefaultDevice")
		let localStore = makeIsolatedStore(prefix: "airship.test.receive.local") {
			bridge.getLocalDisplayAlias()
		}
		let cloudStore = makeIsolatedStore(prefix: "airship.test.receive.cloud") {
			"CloudFallback"
		}
		_ = try await localStore.updateUsername("LocalFelix")
		_ = try await cloudStore.updateUsername("CloudFelix")

		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let sessionStore = SessionAwareUserAccountStore(
			localStore: localStore,
			cloudStore: cloudStore,
			authSessionProvider: authProvider
		)
		let receiveViewModel = ReceiveViewModel(
			coreBridge: bridge,
			authSessionProvider: authProvider,
			accountReader: sessionStore
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "LocalFelix")

		let account = AuthenticatedAccount(
			uid: "uid-felix",
			email: "felix@example.com",
			displayName: "AuthDisplayName"
		)
		authProvider.updateSession(.signedIn(account))
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "CloudFelix")

		authProvider.updateSession(.signedOut)
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "LocalFelix")
	}

	func testReceiveViewModelFallsBackToAccountDisplayNameWhenProfileFetchFails() async throws {
		let bridge = MockCoreBridge(localDisplayAlias: "FallbackDevice")
		let authProvider = InMemoryAuthSessionProvider(initialSession: .signedOut)
		let receiveViewModel = ReceiveViewModel(
			coreBridge: bridge,
			authSessionProvider: authProvider,
			accountReader: FailingUserAccountReader()
		)
		let observerTask = Task { await receiveViewModel.startObservingAuthSession() }
		defer { observerTask.cancel() }

		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "FallbackDevice")

		let account = AuthenticatedAccount(
			uid: "uid-offline",
			email: "offline@example.com",
			displayName: "OfflineCloudUser"
		)
		authProvider.updateSession(.signedIn(account))
		try await Task.sleep(for: .milliseconds(30))
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "OfflineCloudUser")
	}
}
