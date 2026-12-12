import Foundation

public struct DeleteAccountUseCase: Sendable {
	private let identityPort: any LocalIdentityPort
	private let peerDirectoryPort: any PeerDirectoryPort
	private let accountStore: any UserAccountStoring
	private let authService: (any AuthAuthenticating)?
	private let deviceSessionManager: (any AccountDeviceSessionManaging)?
	private let trustedContactsManager: (any TrustedContactsAccountManaging)?

	public init(
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: any PeerDirectoryPort,
		accountStore: any UserAccountStoring,
		authService: (any AuthAuthenticating)? = nil,
		deviceSessionManager: (any AccountDeviceSessionManaging)? = nil,
		trustedContactsManager: (any TrustedContactsAccountManaging)? = nil
	) {
		self.identityPort = identityPort
		self.peerDirectoryPort = peerDirectoryPort
		self.accountStore = accountStore
		self.authService = authService
		self.deviceSessionManager = deviceSessionManager
		self.trustedContactsManager = trustedContactsManager
	}

	public func execute(reauthenticationPassword: String) async throws -> UserAccountProfile {
		if let authService {
			return try await executeCloudDeletion(
				authService: authService,
				password: reauthenticationPassword
			)
		}
		return try await executeLocalDeletion()
	}

	private func executeCloudDeletion(
		authService: any AuthAuthenticating,
		password: String
	) async throws -> UserAccountProfile {
		let validPassword = try AuthValidation.validateAuthPassword(
			password,
			enforceMinimumLength: false
		).get()

		try await authService.reauthenticate(password: validPassword)
		try await trustedContactsManager?.deleteAllContactsForAccount()
		try await deviceSessionManager?.deleteAllAccountDevicesAndClear()
		try await peerDirectoryPort.revokeCloudTrustSession()
		try await accountStore.deleteAccount()
		try await authService.deleteAuthenticatedUser()
		try await identityPort.resetIdentity()
		return try await accountStore.fetchCurrentProfile()
	}

	private func executeLocalDeletion() async throws -> UserAccountProfile {
		try await accountStore.deleteAccount()
		try await identityPort.resetIdentity()
		return try await accountStore.fetchCurrentProfile()
	}
}
