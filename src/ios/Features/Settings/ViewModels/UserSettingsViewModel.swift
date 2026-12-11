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

	private let accountStore: any UserAccountStoring
	private let identitySynchronizer: any LocalIdentitySynchronizing
	private let authSessionProvider: any AuthSessionProviding
	private let authService: (any AuthAuthenticating)?
	private let passwordResetService: (any PasswordResetSending)?
	private let emailDomainValidator: any EmailDomainValidating
	private let trustRevoker: (any CloudTrustRevoking)?
	private let onProfileChanged: @MainActor (UserAccountProfile) -> Void
	private let onDeviceNameChanged: @MainActor (String) -> Void
	private let onIdentityChanged: @MainActor () -> Void
	private let onBeforeSignOut: @MainActor () async -> Void
	private let onBeforeAccountDeletion: @MainActor () async throws -> Void

	public init(
		accountStore: any UserAccountStoring,
		identitySynchronizer: any LocalIdentitySynchronizing,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		authService: (any AuthAuthenticating)? = nil,
		passwordResetService: (any PasswordResetSending)? = nil,
		emailDomainValidator: any EmailDomainValidating = AllowAllEmailDomainValidator(),
		trustRevoker: (any CloudTrustRevoking)? = nil,
		onProfileChanged: @escaping @MainActor (UserAccountProfile) -> Void = { _ in },
		onDeviceNameChanged: @escaping @MainActor (String) -> Void = { _ in },
		onIdentityChanged: @escaping @MainActor () -> Void = {},
		onBeforeSignOut: @escaping @MainActor () async -> Void = {},
		onBeforeAccountDeletion: @escaping @MainActor () async throws -> Void = {}
	) {
		let initialProfile = UserAccountProfile(
			username: identitySynchronizer.currentDeviceAlias(),
			email: "",
			avatarEmoji: identitySynchronizer.currentAvatarEmoji()
		)
		let initialDeviceName = identitySynchronizer.currentDeviceName()
		self.accountStore = accountStore
		self.identitySynchronizer = identitySynchronizer
		let resolvedAuthService = authService ?? (authSessionProvider as? any AuthAuthenticating)
		self.authSessionProvider = authSessionProvider
		self.authService = resolvedAuthService
		self.passwordResetService = passwordResetService ?? resolvedAuthService
		self.emailDomainValidator = emailDomainValidator
		self.trustRevoker = trustRevoker
		self.onProfileChanged = onProfileChanged
		self.onDeviceNameChanged = onDeviceNameChanged
		self.onIdentityChanged = onIdentityChanged
		self.onBeforeSignOut = onBeforeSignOut
		self.onBeforeAccountDeletion = onBeforeAccountDeletion
		self.profile = initialProfile
		self.usernameDraft = initialProfile.username
		self.deviceName = initialDeviceName
		self.deviceNameDraft = initialDeviceName
		self.authSessionState = authSessionProvider.currentSession()
	}

	public func startObservingAuthSession() async {
		for await session in authSessionProvider.observeSession() {
			applyAuthSessionState(session)
		}
	}

	public func loadProfile() async {
		do {
			let loadedProfile = try await accountStore.fetchCurrentProfile()
			if loadedProfile.avatarEmoji != identitySynchronizer.currentAvatarEmoji() {
				try? await identitySynchronizer.syncAvatarEmoji(loadedProfile.avatarEmoji)
			}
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
			let validatedUsername = try validateAccountUsername(usernameDraft).get()
			let updatedProfile = try await accountStore.updateUsername(validatedUsername)
			try await identitySynchronizer.syncDeviceAlias(updatedProfile.username)
			let successMessage = isAuthenticated ? "Username updated" : "Device alias updated"
			applySuccess(profile: updatedProfile, message: successMessage)
			onIdentityChanged()
		} catch {
			recordFailure(error)
		}
	}

	public func selectAvatarEmoji(_ emoji: String) async {
		guard !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let validatedEmoji = try validateAvatarEmoji(emoji).get()
			let updatedProfile = try await accountStore.updateAvatarEmoji(validatedEmoji)
			try await identitySynchronizer.syncAvatarEmoji(updatedProfile.avatarEmoji)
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
			let validatedName = try validateDeviceName(deviceNameDraft).get()
			try await identitySynchronizer.syncDeviceName(validatedName)
			deviceName = identitySynchronizer.currentDeviceName()
			deviceNameDraft = deviceName
			statusMessage = UserSettingsDisplayCopy.deviceNameUpdatedMessage
			errorMessage = nil
			onDeviceNameChanged(deviceName)
			onIdentityChanged()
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
		guard requireAuthenticatedSession(), !isSaving, let authService else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			try await trustRevoker?.revokeCloudTrustSession()
			await onBeforeSignOut()
			try await authService.signOut()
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
			if let authService {
				try await performCloudAccountDeletion(
					authService: authService,
					password: reauthenticationPassword
				)
			} else {
				try await performLocalAccountDeletion()
			}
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

	private func clearPasswordChangeDrafts() {
		currentPasswordDraft = ""
		newPasswordDraft = ""
		confirmNewPasswordDraft = ""
	}

	private func performCloudAccountDeletion(
		authService: any AuthAuthenticating,
		password: String
	) async throws {
		let validPassword = try AuthValidation.validateAuthPassword(
			password,
			enforceMinimumLength: false
		).get()

		try await authService.reauthenticate(password: validPassword)
		try await trustRevoker?.revokeCloudTrustSession()
		try await onBeforeAccountDeletion()
		try await accountStore.deleteAccount()
		try await authService.deleteAuthenticatedUser()
		try await finalizeDeletedIdentity(message: UserSettingsDisplayCopy.cloudAccountDeletedMessage)
		deleteReauthPasswordDraft = ""
	}

	private func performLocalAccountDeletion() async throws {
		try await accountStore.deleteAccount()
		try await finalizeDeletedIdentity(message: "Local account deleted")
	}

	private func finalizeDeletedIdentity(message: String) async throws {
		try await identitySynchronizer.resetDeviceIdentity()
		let resetProfile = try await accountStore.fetchCurrentProfile()
		deviceName = identitySynchronizer.currentDeviceName()
		deviceNameDraft = deviceName

		didDeleteAccount = true
		applySuccess(profile: resetProfile, message: message)
		onIdentityChanged()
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
		onProfileChanged(updatedProfile)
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
