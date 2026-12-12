import AirShipDomain
import Foundation

public final class CoreBridgeIdentitySynchronizer: LocalIdentitySynchronizing {
	private let identityPort: any LocalIdentityPort

	public init(identityPort: any LocalIdentityPort) {
		self.identityPort = identityPort
	}

	public func currentDeviceAlias() -> String {
		identityPort.currentIdentity().displayAlias
	}

	public func currentAvatarEmoji() -> String {
		identityPort.currentIdentity().avatarEmoji
	}

	public func currentDeviceName() -> String {
		identityPort.currentIdentity().deviceName
	}

	public func syncDeviceAlias(_ updatedAlias: String) async throws {
		try await identityPort.updateAlias(updatedAlias)
	}

	public func syncAvatarEmoji(_ updatedEmoji: String) async throws {
		try await identityPort.updateAvatarEmoji(updatedEmoji)
	}

	public func syncDeviceName(_ updatedDeviceName: String) async throws {
		try await identityPort.updateDeviceName(updatedDeviceName)
	}

	public func resetDeviceIdentity() async throws {
		try await identityPort.resetIdentity()
	}
}
