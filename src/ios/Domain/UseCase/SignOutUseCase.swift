import Foundation

public struct SignOutUseCase: Sendable {
	private let peerDirectoryPort: any PeerDirectoryPort
	private let authService: any AuthAuthenticating
	private let deviceSessionManager: (any AccountDeviceSessionManaging)?
	private let trustedContactsManager: (any TrustedContactsAccountManaging)?

	public init(
		peerDirectoryPort: any PeerDirectoryPort,
		authService: any AuthAuthenticating,
		deviceSessionManager: (any AccountDeviceSessionManaging)? = nil,
		trustedContactsManager: (any TrustedContactsAccountManaging)? = nil
	) {
		self.peerDirectoryPort = peerDirectoryPort
		self.authService = authService
		self.deviceSessionManager = deviceSessionManager
		self.trustedContactsManager = trustedContactsManager
	}

	public func execute() async throws {
		await deviceSessionManager?.unregisterCurrentDeviceAndClear()
		try await peerDirectoryPort.revokeCloudTrustSession()
		await trustedContactsManager?.revokeLocalSavedPeers()
		try await authService.signOut()
	}
}
