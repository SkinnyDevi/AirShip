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

private final class SpyNetworkTransportPort: NetworkTransportPort, @unchecked Sendable {
	private let lock = NSLock()
	private var events: [String] = []

	var networkStateStream: AsyncStream<NetworkInterfaceState> {
		AsyncStream { $0.finish() }
	}

	func start() async throws {
		lock.withLock { events.append("start") }
	}

	func stop() async throws {
		lock.withLock { events.append("stop") }
	}

	func restart() async throws {
		lock.withLock { events.append("restart") }
	}

	func refreshDiscovery() async throws {
		lock.withLock { events.append("refreshDiscovery") }
	}

	func handleAppForegrounded() async throws {
		lock.withLock { events.append("foreground") }
	}

	func recordedEvents() -> [String] {
		lock.withLock { events }
	}
}

private final class SpySessionValidator: AuthSessionValidating, @unchecked Sendable {
	private let lock = NSLock()
	private var validationCountValue = 0

	@discardableResult
	func validateCurrentSession() async -> AuthSessionState {
		lock.withLock { validationCountValue += 1 }
		return .signedOut
	}

	func validationCount() -> Int {
		lock.withLock { validationCountValue }
	}
}

final class AppLifecycleCoordinatorTests: XCTestCase {
	func testStartAndPhaseTransitionsDriveNetworkTransportPort() async {
		let spyPort = SpyNetworkTransportPort()
		let spyValidator = SpySessionValidator()
		let coordinator = AppLifecycleCoordinator(
			networkTransportPort: spyPort,
			authSessionValidator: spyValidator,
			stopsTransportOnBackground: true
		)

		await coordinator.start()
		await coordinator.handlePhaseChange(.inactive)
		await coordinator.handlePhaseChange(.background)
		await coordinator.handlePhaseChange(.active)

		XCTAssertEqual(spyPort.recordedEvents(), ["start", "stop", "foreground"])
		XCTAssertEqual(spyValidator.validationCount(), 2)
	}

	func testBackgroundTransitionSkipsStopWhenConfiguredOff() async {
		let spyPort = SpyNetworkTransportPort()
		let coordinator = AppLifecycleCoordinator(
			networkTransportPort: spyPort,
			stopsTransportOnBackground: false
		)

		await coordinator.handlePhaseChange(.background)
		await coordinator.handlePhaseChange(.active)

		XCTAssertEqual(spyPort.recordedEvents(), ["foreground"])
	}
}
