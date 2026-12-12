import Combine
import Foundation

@MainActor
public final class HomeViewModel: ObservableObject {
	@Published public private(set) var userNameId: String
	@Published public private(set) var fingerprint: String
	@Published public var selectedMode: ModeSwitchOption

	private let identityPort: any LocalIdentityPort

	public init(identityPort: any LocalIdentityPort, initialMode: ModeSwitchOption = .receive) {
		self.identityPort = identityPort
		let identity = identityPort.currentIdentity()
		self.userNameId = identity.userNameId
		self.fingerprint = identity.fingerprintHex
		self.selectedMode = initialMode
	}

	public func refreshIdentity() {
		let identity = identityPort.currentIdentity()
		userNameId = identity.userNameId
		fingerprint = identity.fingerprintHex
	}
}
