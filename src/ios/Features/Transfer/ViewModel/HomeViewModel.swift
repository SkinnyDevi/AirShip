import AirShipDomain
import AirShipDesignSystem
import Combine
import Foundation

@MainActor
public final class HomeViewModel: ObservableObject {
	@Published public private(set) var userNameId: String
	@Published public private(set) var fingerprint: String
	@Published public var selectedMode: ModeSwitchOption

	private let identityPort: any LocalIdentityPort
	private var identityObservationTask: Task<Void, Never>?

	public init(identityPort: any LocalIdentityPort, initialMode: ModeSwitchOption = .receive) {
		self.identityPort = identityPort
		let identity = identityPort.currentIdentity()
		self.userNameId = identity.userNameId
		self.fingerprint = identity.fingerprintHex
		self.selectedMode = initialMode
		startObservingIdentity()
	}

	deinit {
		identityObservationTask?.cancel()
	}

	private func startObservingIdentity() {
		let stream = identityPort.identityStream
		identityObservationTask = Task { [weak self] in
			for await updatedIdentity in stream {
				guard !Task.isCancelled else { break }
				self?.applyIdentity(updatedIdentity)
			}
		}
	}

	private func applyIdentity(_ identity: LocalDeviceIdentity) {
		userNameId = identity.userNameId
		fingerprint = identity.fingerprintHex
	}
}
