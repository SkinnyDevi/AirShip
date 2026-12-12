import AirShipDomain
import Combine
import Foundation

public enum UserSettingsDisplayCopy {
	public static var guestAliasSectionTitle: String {
		AirShipLocalization.string("Local Device Alias")
	}
	public static var signedInAliasSectionTitle: String {
		AirShipLocalization.string("Username")
	}
	public static var guestAliasSaveButtonTitle: String {
		AirShipLocalization.string("Save Device Alias")
	}
	public static var signedInAliasSaveButtonTitle: String {
		AirShipLocalization.string("Save Username")
	}
	public static var deviceNameSectionTitle: String {
		AirShipLocalization.string("Device Name")
	}
	public static var deviceNameSaveButtonTitle: String {
		AirShipLocalization.string("Save Device Name")
	}
	public static var deviceNameUpdatedMessage: String {
		AirShipLocalization.string("Device name updated")
	}
	public static var deviceNameFootnote: String {
		AirShipLocalization.string("Identifies this physical device on LAN (e.g., Felix's iPhone).")
	}
	public static var guestModeFootnote: String {
		AirShipLocalization.string(
			"Offline mode: your device alias and avatar emoji are stored locally for LAN discovery. Sign in to sync your profile and Trust List."
		)
	}
	public static var signedInModeFootnote: String {
		AirShipLocalization.string(
			"Synced with your AirShip cloud account and broadcast as your LAN device alias."
		)
	}
	public static var passwordResetSentMessage: String {
		AirShipLocalization.string("Password reset email sent. Check your inbox.")
	}
	public static var passwordUpdatedMessage: String {
		AirShipLocalization.string("Password updated.")
	}
	public static var signedOutMessage: String {
		AirShipLocalization.string("Signed out. Switched to offline guest mode.")
	}
	public static var cloudAccountDeletedMessage: String {
		AirShipLocalization.string("Account deleted.")
	}
}

private final class NoOpPeerDirectoryPort: PeerDirectoryPort {
	var peersStream: AsyncStream<[Peer]> { AsyncStream { $0.finish() } }
	func listPeers() async throws -> [Peer] { [] }
	func addPeer(_ peer: Peer) async throws {}
	func removePeer(id: String) async throws -> Bool { false }
	func setPeerTrust(id: String, isTrusted: Bool) async throws {}
	func revokeCloudTrustSession() async throws {}
}

@MainActor
public final class UserSettingsViewModel: ObservableObject {
	@Published public private(set) var profile: UserAccountProfile
	@Published public var usernameDraft: String
	@Published public private(set) var deviceName: String
	@Published public var deviceNameDraft: String
	@Published public var currentPasswordDraft: String = ""
	@Published public var newPasswordDraft: String = ""
	@Published public var confirmNewPasswordDraft: String = ""
	@Published public var deleteReauthPasswordDraft: String = ""
	@Published public private(set) var isSaving: Bool = false
	@Published public private(set) var statusMessage: String?
	@Published public private(set) var errorMessage: String?
	@Published public private(set) var didChangePassword: Bool = false
	@Published public private(set) var didDeleteAccount: Bool = false
	@Published public private(set) var authSessionState: AuthSessionState

	public var isAuthenticated: Bool {
		authSessionState.isAuthenticated
	}

	public var showsCloudAccountControls: Bool {
		isAuthenticated
	}

	public var newPasswordRequirements: PasswordRequirementStatus {
		AuthValidation.evaluatePasswordRequirements(newPasswordDraft)
	}

	public var doNewPasswordsMatch: Bool {
		!newPasswordDraft.isEmpty && newPasswordDraft == confirmNewPasswordDraft
	}

	public var canSubmitPasswordChange: Bool {
		!isSaving
			&& !currentPasswordDraft.isEmpty
			&& !newPasswordDraft.isEmpty
			&& !confirmNewPasswordDraft.isEmpty
	}

	public var activeAccountEmail: String {
		guard case .signedIn(let account) = authSessionState else {
			return profile.email
		}
		let trimmed = account.email.trimmingCharacters(in: .whitespacesAndNewlines)
		return trimmed.isEmpty ? profile.email : trimmed
	}

	public var aliasSectionTitle: String {
		isAuthenticated
			? UserSettingsDisplayCopy.signedInAliasSectionTitle
			: UserSettingsDisplayCopy.guestAliasSectionTitle
	}

	public var aliasSaveButtonTitle: String {
		isAuthenticated
			? UserSettingsDisplayCopy.signedInAliasSaveButtonTitle
			: UserSettingsDisplayCopy.guestAliasSaveButtonTitle
	}

	public var accountModeFootnote: String {
		isAuthenticated
			? UserSettingsDisplayCopy.signedInModeFootnote
			: UserSettingsDisplayCopy.guestModeFootnote
	}

	private let identityPort: any LocalIdentityPort
	private let authSessionProvider: any AuthSessionProviding
	private let authService: (any AuthAuthenticating)?
	private let passwordResetService: (any PasswordResetSending)?
	private let emailDomainValidator: any EmailDomainValidating
	private let updateUserProfileUseCase: UpdateUserProfileUseCase
	private let signOutUseCase: SignOutUseCase?
	private let deleteAccountUseCase: DeleteAccountUseCase

	public init(
		accountStore: any UserAccountStoring,
		identityPort: any LocalIdentityPort,
		peerDirectoryPort: (any PeerDirectoryPort)? = nil,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		authService: (any AuthAuthenticating)? = nil,
		passwordResetService: (any PasswordResetSending)? = nil,
		emailDomainValidator: any EmailDomainValidating = AllowAllEmailDomainValidator(),
		deviceSessionManager: (any AccountDeviceSessionManaging)? = nil,
		trustedContactsManager: (any TrustedContactsAccountManaging)? = nil,
		updateUserProfileUseCase: UpdateUserProfileUseCase? = nil,
		signOutUseCase: SignOutUseCase? = nil,
		deleteAccountUseCase: DeleteAccountUseCase? = nil
	) {
		let resolvedPeerDirectoryPort = peerDirectoryPort ?? NoOpPeerDirectoryPort()
		let initialIdentity = identityPort.currentIdentity()
		let initialProfile = UserAccountProfile(
			username: initialIdentity.displayAlias,
			email: "",
			avatarEmoji: initialIdentity.avatarEmoji
		)
		let resolvedAuthService = authService ?? (authSessionProvider as? any AuthAuthenticating)
		self.identityPort = identityPort
		self.authSessionProvider = authSessionProvider
		self.authService = resolvedAuthService
		self.passwordResetService = passwordResetService ?? resolvedAuthService
		self.emailDomainValidator = emailDomainValidator
		self.updateUserProfileUseCase =
			updateUserProfileUseCase
			?? UpdateUserProfileUseCase(
				accountStore: accountStore,
				identityPort: identityPort,
				deviceSessionManager: deviceSessionManager
			)
		self.signOutUseCase =
			signOutUseCase
			?? resolvedAuthService.map {
				SignOutUseCase(
					peerDirectoryPort: resolvedPeerDirectoryPort,
					authService: $0,
					deviceSessionManager: deviceSessionManager,
					trustedContactsManager: trustedContactsManager
				)
			}
		self.deleteAccountUseCase =
			deleteAccountUseCase
			?? DeleteAccountUseCase(
				identityPort: identityPort,
				peerDirectoryPort: resolvedPeerDirectoryPort,
				accountStore: accountStore,
				authService: resolvedAuthService,
				deviceSessionManager: deviceSessionManager,
				trustedContactsManager: trustedContactsManager
			)
		self.profile = initialProfile
		self.usernameDraft = initialProfile.username
		self.deviceName = initialIdentity.deviceName
		self.deviceNameDraft = initialIdentity.deviceName
		self.authSessionState = authSessionProvider.currentSession()
	}

	public func startObservingAuthSession() async {
		for await session in authSessionProvider.observeSession() {
			applyAuthSessionState(session)
		}
	}

	public func loadProfile() async {
		do {
			let loadedProfile = try await updateUserProfileUseCase.loadAndSyncProfile()
			applyProfile(loadedProfile)
			errorMessage = nil
		} catch {
			recordFailure(error)
		}
	}

	public func saveUsername() async {
		guard !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let updatedProfile = try await updateUserProfileUseCase.updateUsername(usernameDraft)
			let successMessage = isAuthenticated ? "Username updated" : "Device alias updated"
			applySuccess(profile: updatedProfile, message: successMessage)
		} catch {
			recordFailure(error)
		}
	}

	public func selectAvatarEmoji(_ emoji: String) async {
		guard !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let updatedProfile = try await updateUserProfileUseCase.updateAvatarEmoji(emoji)
			applySuccess(profile: updatedProfile, message: "Profile emoji updated")
		} catch {
			recordFailure(error)
		}
	}

	public func saveDeviceName() async {
		guard !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let updatedName = try await updateUserProfileUseCase.updateDeviceName(deviceNameDraft)
			deviceName = updatedName
			deviceNameDraft = updatedName
			statusMessage = UserSettingsDisplayCopy.deviceNameUpdatedMessage
			errorMessage = nil
		} catch {
			recordFailure(error)
		}
	}

	public func preparePasswordResetSheet() {
		clearPasswordChangeDrafts()
		didChangePassword = false
		dismissFeedback()
	}

	public func confirmPasswordChange() async {
		guard requireAuthenticatedSession(), !isSaving, let authService else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			try await performPasswordChange(using: authService)
		} catch {
			didChangePassword = false
			recordFailure(error)
		}
	}

	public func sendPasswordReset() async {
		guard requireAuthenticatedSession(), !isSaving, let passwordResetService else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let validEmail = try validateAccountEmail(activeAccountEmail).get()
			try await emailDomainValidator.ensureDomainCanReceiveEmail(for: validEmail)
			try await passwordResetService.sendPasswordReset(email: validEmail)
			errorMessage = nil
			statusMessage = UserSettingsDisplayCopy.passwordResetSentMessage
		} catch {
			recordFailure(error)
		}
	}

	public func signOut() async {
		guard requireAuthenticatedSession(), !isSaving, let signOutUseCase else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			try await signOutUseCase.execute()
			clearPasswordChangeDrafts()
			didChangePassword = false
			deleteReauthPasswordDraft = ""
			errorMessage = nil
			statusMessage = UserSettingsDisplayCopy.signedOutMessage
		} catch {
			recordFailure(error)
		}
	}

	public func confirmDeleteAccount() async {
		await deleteAccount(reauthenticationPassword: deleteReauthPasswordDraft)
	}

	public func deleteAccount() async {
		await deleteAccount(reauthenticationPassword: deleteReauthPasswordDraft)
	}

	public func deleteAccount(reauthenticationPassword: String) async {
		guard requireAuthenticatedSession(), !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let resetProfile = try await deleteAccountUseCase.execute(
				reauthenticationPassword: reauthenticationPassword
			)
			let message =
				authService != nil
				? UserSettingsDisplayCopy.cloudAccountDeletedMessage
				: "Local account deleted"
			finalizeDeletedProfile(resetProfile, message: message)
		} catch {
			didDeleteAccount = false
			recordFailure(error)
		}
	}

	public func dismissFeedback() {
		statusMessage = nil
		errorMessage = nil
	}

	private func performPasswordChange(using authService: any AuthAuthenticating) async throws {
		let validCurrentPassword = try AuthValidation.validateAuthPassword(
			currentPasswordDraft,
			enforceMinimumLength: false
		).get()
		let validNewPassword = try AuthValidation.validateAuthPassword(
			newPasswordDraft,
			enforceMinimumLength: true
		).get()
		try AuthValidation.validatePasswordConfirmation(
			password: validNewPassword,
			confirmation: confirmNewPasswordDraft
		).get()

		try await authService.changePassword(
			currentPassword: validCurrentPassword,
			newPassword: validNewPassword
		)

		clearPasswordChangeDrafts()
		didChangePassword = true
		errorMessage = nil
		statusMessage = UserSettingsDisplayCopy.passwordUpdatedMessage
	}

	private func finalizeDeletedProfile(_ resetProfile: UserAccountProfile, message: String) {
		deviceName = identityPort.currentIdentity().deviceName
		deviceNameDraft = deviceName
		deleteReauthPasswordDraft = ""
		didDeleteAccount = true
		applySuccess(profile: resetProfile, message: message)
	}

	private func clearPasswordChangeDrafts() {
		currentPasswordDraft = ""
		newPasswordDraft = ""
		confirmNewPasswordDraft = ""
	}

	private func requireAuthenticatedSession() -> Bool {
		guard !isAuthenticated else { return true }
		statusMessage = nil
		errorMessage = AuthError.authenticationRequired.errorDescription
		return false
	}

	private func applyAuthSessionState(_ session: AuthSessionState) {
		authSessionState = session
	}

	private func applyProfile(_ updatedProfile: UserAccountProfile) {
		profile = updatedProfile
		usernameDraft = updatedProfile.username
	}

	private func applySuccess(profile updatedProfile: UserAccountProfile, message: String) {
		applyProfile(updatedProfile)
		statusMessage = message
		errorMessage = nil
	}

	private func recordFailure(_ error: Error) {
		statusMessage = nil
		errorMessage = error.localizedDescription
	}
}
