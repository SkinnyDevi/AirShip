import Combine
import Foundation

public enum UserSettingsDisplayCopy {
	public static let guestAliasSectionTitle = "Local Device Alias"
	public static let signedInAliasSectionTitle = "Username"
	public static let guestAliasSaveButtonTitle = "Save Device Alias"
	public static let signedInAliasSaveButtonTitle = "Save Username"
	public static let guestModeFootnote =
		"Offline mode: your device alias and avatar emoji are stored locally for LAN discovery. Sign in to sync your profile and Trust List."
	public static let signedInModeFootnote =
		"Synced with your AirShip cloud account and broadcast as your LAN device alias."
}

@MainActor
public final class UserSettingsViewModel: ObservableObject {
	@Published public private(set) var profile: UserAccountProfile
	@Published public var usernameDraft: String
	@Published public var emailDraft: String
	@Published public private(set) var isSaving: Bool = false
	@Published public private(set) var statusMessage: String?
	@Published public private(set) var errorMessage: String?
	@Published public private(set) var didDeleteAccount: Bool = false
	@Published public private(set) var authSessionState: AuthSessionState

	public var isAuthenticated: Bool {
		authSessionState.isAuthenticated
	}

	public var showsCloudAccountControls: Bool {
		isAuthenticated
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
	private let onProfileChanged: @MainActor (UserAccountProfile) -> Void
	private let onIdentityChanged: @MainActor () -> Void

	public init(
		accountStore: any UserAccountStoring,
		identitySynchronizer: any LocalIdentitySynchronizing,
		authSessionProvider: any AuthSessionProviding = InMemoryAuthSessionProvider(
			initialSession: .signedOut),
		onProfileChanged: @escaping @MainActor (UserAccountProfile) -> Void = { _ in },
		onIdentityChanged: @escaping @MainActor () -> Void = {}
	) {
		let initialProfile = UserAccountProfile(
			username: identitySynchronizer.currentDeviceAlias(),
			email: "",
			avatarEmoji: UserAccountDefaults.defaultAvatarEmoji
		)
		self.accountStore = accountStore
		self.identitySynchronizer = identitySynchronizer
		self.authSessionProvider = authSessionProvider
		self.onProfileChanged = onProfileChanged
		self.onIdentityChanged = onIdentityChanged
		self.profile = initialProfile
		self.usernameDraft = initialProfile.username
		self.emailDraft = initialProfile.email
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

	public func saveEmail() async {
		guard requireAuthenticatedSession(), !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			let validatedEmail = try validateAccountEmail(emailDraft).get()
			let updatedProfile = try await accountStore.updateEmail(validatedEmail)
			applySuccess(profile: updatedProfile, message: "Email updated")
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
			applySuccess(profile: updatedProfile, message: "Profile emoji updated")
		} catch {
			recordFailure(error)
		}
	}

	public func deleteAccount() async {
		guard requireAuthenticatedSession(), !isSaving else { return }
		isSaving = true
		defer { isSaving = false }

		do {
			try await accountStore.deleteAccount()
			try await identitySynchronizer.resetDeviceIdentity()
			let resetProfile = try await accountStore.fetchCurrentProfile()
			didDeleteAccount = true
			applySuccess(profile: resetProfile, message: "Local account deleted")
			onIdentityChanged()
		} catch {
			didDeleteAccount = false
			recordFailure(error)
		}
	}

	public func dismissFeedback() {
		statusMessage = nil
		errorMessage = nil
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
		emailDraft = updatedProfile.email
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
