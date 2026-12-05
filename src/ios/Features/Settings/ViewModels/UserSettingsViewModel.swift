import Combine
import Foundation

// -----------------------------------------------------------------------------
// 1. UserSettingsViewModel (Account Profile, Validation & Deletion Flow)
// -----------------------------------------------------------------------------

@MainActor
public final class UserSettingsViewModel: ObservableObject {
	@Published public private(set) var profile: UserAccountProfile
	@Published public var usernameDraft: String
	@Published public var emailDraft: String
	@Published public private(set) var isSaving: Bool = false
	@Published public private(set) var statusMessage: String?
	@Published public private(set) var errorMessage: String?
	@Published public private(set) var didDeleteAccount: Bool = false

	private let accountStore: any UserAccountStoring
	private let identitySynchronizer: any LocalIdentitySynchronizing
	private let onProfileChanged: @MainActor (UserAccountProfile) -> Void
	private let onIdentityChanged: @MainActor () -> Void

	public init(
		accountStore: any UserAccountStoring,
		identitySynchronizer: any LocalIdentitySynchronizing,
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
		self.onProfileChanged = onProfileChanged
		self.onIdentityChanged = onIdentityChanged
		self.profile = initialProfile
		self.usernameDraft = initialProfile.username
		self.emailDraft = initialProfile.email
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
			applySuccess(profile: updatedProfile, message: "Username updated")
			onIdentityChanged()
		} catch {
			recordFailure(error)
		}
	}

	public func saveEmail() async {
		guard !isSaving else { return }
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
		guard !isSaving else { return }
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
