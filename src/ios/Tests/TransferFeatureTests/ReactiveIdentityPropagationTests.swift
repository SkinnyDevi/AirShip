import Foundation
import XCTest

@testable import AirShipDomain
@testable import AirShipDesignSystem
@testable import FeatureTransfer
@testable import FeatureTrustList
@testable import FeatureSettings
@testable import AirShipCoreBridge
import AirShipTestSupport

private func waitUntilCondition(
	timeout: Duration = .milliseconds(500),
	condition: @MainActor () -> Bool
) async {
	let clock = ContinuousClock()
	let deadline = clock.now + timeout
	while clock.now < deadline {
		if await condition() {
			return
		}
		try? await Task.sleep(for: .milliseconds(10))
	}
}

@MainActor
final class ReactiveIdentityPropagationTests: XCTestCase {
	func testHomeReceiveAndTrustListObserveLocalIdentityStreamAutomatically() async throws {
		let identityPort = FakeLocalIdentityPort(
			userNameId: "USER_INITIAL",
			displayAlias: "Initial Alias",
			fingerprintHex: String(repeating: "1", count: 64)
		)
		let peerPort = FakePeerDirectoryPort()
		let receiverPort = FakePackageReceiverPort()
		let networkPort = FakeNetworkTransportPort()

		let homeViewModel = HomeViewModel(identityPort: identityPort)
		let receiveViewModel = ReceiveViewModel(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			packageReceiverPort: receiverPort,
			networkTransportPort: networkPort
		)
		let trustListViewModel = TrustListViewModel(
			identityPort: identityPort,
			peerDirectoryPort: peerPort,
			networkTransportPort: networkPort
		)

		try await identityPort.updateAlias("Renamed Alias")
		await waitUntilCondition { receiveViewModel.localDisplayAlias == "Renamed Alias" }
		XCTAssertEqual(receiveViewModel.localDisplayAlias, "Renamed Alias")

		try await identityPort.resetIdentity()
		let resetIdentity = identityPort.currentIdentity()
		await waitUntilCondition {
			homeViewModel.userNameId == resetIdentity.userNameId
				&& receiveViewModel.localUserNameId == resetIdentity.userNameId
				&& trustListViewModel.localUserNameId == resetIdentity.userNameId
		}

		XCTAssertEqual(homeViewModel.userNameId, resetIdentity.userNameId)
		XCTAssertEqual(homeViewModel.fingerprint, resetIdentity.fingerprintHex)
		XCTAssertEqual(receiveViewModel.localUserNameId, resetIdentity.userNameId)
		XCTAssertEqual(trustListViewModel.localUserNameId, resetIdentity.userNameId)
	}

	func testSettingsViewModelReflectsIdentityAndAppearanceChangesWithoutRelay() async throws {
		let identityPort = FakeLocalIdentityPort(
			userNameId: "USER_SETTINGS_1",
			displayAlias: "Initial Name",
			fingerprintHex: String(repeating: "a", count: 64)
		)
		let networkPort = FakeNetworkTransportPort(initialState: .starting)
		let peerPort = FakePeerDirectoryPort()
		let suiteName = "airship.test.reactive.\(UUID().uuidString)"
		addTeardownBlock {
			UserDefaults.standard.removePersistentDomain(forName: suiteName)
		}
		let accountStore = LocalUserAccountStore(suiteName: suiteName) {
			identityPort.currentIdentity().displayAlias
		}
		let appearanceStore = LocalAppearancePreferencesStore(suiteName: suiteName)

		let settingsViewModel = SettingsViewModel(
			identityPort: identityPort,
			networkTransportPort: networkPort,
			peerDirectoryPort: peerPort,
			accountStore: accountStore,
			appearanceStore: appearanceStore
		)

		settingsViewModel.appearanceViewModel.selectMode(.dark)
		XCTAssertEqual(settingsViewModel.selectedAppearanceMode, .dark)

		try await identityPort.resetIdentity()
		let resetFingerprint = identityPort.currentIdentity().fingerprintHex
		await waitUntilCondition {
			settingsViewModel.certificateFingerprint == resetFingerprint
				&& settingsViewModel.localNetworkDiscoveryViewModel.certificateFingerprint
					== resetFingerprint
		}
		XCTAssertEqual(settingsViewModel.certificateFingerprint, resetFingerprint)
		XCTAssertEqual(
			settingsViewModel.localNetworkDiscoveryViewModel.certificateFingerprint,
			resetFingerprint
		)
	}
}
