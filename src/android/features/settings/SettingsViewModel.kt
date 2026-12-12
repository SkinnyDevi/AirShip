package com.airship.features.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.NetworkInterfaceState
import com.airship.designsystem.AirShipLocalization
import com.airship.designsystem.AppearanceMode
import com.airship.features.auth.AccountDeviceRegistryCoordinator
import com.airship.features.auth.AllowAllEmailDomainValidator
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthService
import com.airship.features.auth.AuthSessionState
import com.airship.features.auth.AuthValidation
import com.airship.features.auth.AuthenticatedAccount
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.EmailDomainValidating
import com.airship.features.auth.TrustedContactsResult
import com.airship.features.auth.TrustedContactsSyncCoordinator
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

// -----------------------------------------------------------------------------
// 1. Destinations & Pure App Version Formatting
// -----------------------------------------------------------------------------

private object AppVersionDefaults {
    const val FallbackShortVersion = "1.0.0"
    const val DefaultNetworkStatus = "Wi-Fi LAN Active"
}

enum class SettingsDestination {
    Root,
    UserSettings,
    Permissions,
    LocalNetworkDiscovery
}

fun formattedAppVersionDescription(
    shortVersion: String?,
    buildIdentifier: String?
): String {
    val normalizedVersion = shortVersion?.trim()?.takeIf { it.isNotEmpty() }
        ?: AppVersionDefaults.FallbackShortVersion
    val normalizedBuild = buildIdentifier?.trim()?.takeIf { it.isNotEmpty() }
        ?: return "AirShip v$normalizedVersion"
    return "AirShip v$normalizedVersion ($normalizedBuild)"
}

// -----------------------------------------------------------------------------
// 2. Settings UI State
// -----------------------------------------------------------------------------

data class SettingsUiState(
    val destination: SettingsDestination = SettingsDestination.Root,
    val profile: UserAccountProfile = UserAccountProfile(username = ""),
    val deviceName: String = "",
    val authSession: AuthSessionState = AuthSessionState.SignedOut,
    val hasCloudAuthEnabled: Boolean = false,
    val appearanceMode: AppearanceMode = AppearanceMode.Auto,
    val permissionItems: List<AppPermissionItem> = emptyList(),
    val destinationFolderPath: String = "Downloads/AirShip",
    val networkState: NetworkInterfaceState = NetworkInterfaceState.Active,
    val certificateFingerprint: String = "",
    val appVersionDescription: String = formattedAppVersionDescription(null, null),
    val isRestartingNetwork: Boolean = false,
    val feedbackMessage: String? = null
) {
    val deviceAlias: String get() = profile.username
    val networkStatus: String get() = networkState.statusDescription
}

// -----------------------------------------------------------------------------
// 3. Settings ViewModel
// -----------------------------------------------------------------------------

class SettingsViewModel(
    private val coreBridge: AirShipCoreBridge,
    private val appearanceStore: AppearancePreferencesStore = InMemoryAppearancePreferencesStore(),
    private val userAccountStore: UserAccountStore = InMemoryUserAccountStore(),
    private val cloudUserAccountStore: CloudUserAccountStore? = null,
    private val permissionInspector: PermissionInspector = MockPermissionInspector(),
    private val authService: AuthService? = null,
    private val emailDomainValidator: EmailDomainValidating = AllowAllEmailDomainValidator(),
    private val deviceRegistryCoordinator: AccountDeviceRegistryCoordinator? = null,
    private val trustedContactsCoordinator: TrustedContactsSyncCoordinator? = null,
    appVersionDescription: String = formattedAppVersionDescription(AppVersionDefaults.FallbackShortVersion, null),
    private val onLocalIdentityChanged: () -> Unit = {}
) : ViewModel() {

    private val initialProfile = userAccountStore.loadProfile(coreBridge.getLocalUserNameId())
    private val initialNetworkState = coreBridge.getNetworkState()

    private val _uiState = MutableStateFlow(
        SettingsUiState(
            profile = initialProfile,
            deviceName = coreBridge.getLocalDeviceName(),
            authSession = authService?.currentSession ?: AuthSessionState.SignedOut,
            hasCloudAuthEnabled = authService != null,
            appearanceMode = appearanceStore.loadAppearanceMode(),
            permissionItems = permissionInspector.inspectPermissions(initialNetworkState),
            networkState = initialNetworkState,
            certificateFingerprint = coreBridge.getLocalFingerprint(),
            appVersionDescription = appVersionDescription
        )
    )
    val uiState: StateFlow<SettingsUiState> = _uiState.asStateFlow()

    private var isObservingNetwork = false
    private var accountDeletionObserverJob: Job? = null
    private var isDeletingAccountLocally = false

    init {
        observeAuthSession()
    }

    private fun observeAuthSession() {
        val service = authService ?: return
        viewModelScope.launch {
            service.sessionFlow.collect { session ->
                coreBridge.setAuthenticatedSession(session.isAuthenticated)
                _uiState.update { it.copy(authSession = session) }
                when (session) {
                    is AuthSessionState.SignedIn -> {
                        val sessionCheck = service.verifyActiveSession()
                        if (sessionCheck is AuthResult.Failure) {
                            handleRemoteAccountDeleted()
                            return@collect
                        }
                        syncCloudProfileForSignedInAccount(session.account)
                        startObservingRemoteAccountDeletion(session.account.uid)
                        deviceRegistryCoordinator?.syncCurrentDeviceForAccount(session.account.uid)
                    }
                    AuthSessionState.SignedOut -> {
                        accountDeletionObserverJob?.cancel()
                        accountDeletionObserverJob = null
                        deviceRegistryCoordinator?.clearLocalDeviceCache()
                    }
                }
            }
        }
    }

    fun verifyCloudSessionOnForeground() {
        val service = authService ?: return
        if (!service.currentSession.isAuthenticated) return
        viewModelScope.launch {
            if (service.verifyActiveSession() is AuthResult.Failure) {
                handleRemoteAccountDeleted()
            }
        }
    }

    private fun startObservingRemoteAccountDeletion(uid: String) {
        accountDeletionObserverJob?.cancel()
        val cloudStore = cloudUserAccountStore ?: return
        accountDeletionObserverJob = viewModelScope.launch {
            cloudStore.observeAccountDeleted(uid).collect {
                if (isDeletingAccountLocally) return@collect
                if (authService?.currentSession?.currentAccount?.uid != uid) return@collect
                viewModelScope.launch { handleRemoteAccountDeleted() }
            }
        }
    }

    private suspend fun handleRemoteAccountDeleted() {
        val jobToCancel = accountDeletionObserverJob
        accountDeletionObserverJob = null
        jobToCancel?.cancel()
        coreBridge.setAuthenticatedSession(false)
        deviceRegistryCoordinator?.clearLocalDeviceCache()
        trustedContactsCoordinator?.revokeLocalSavedPeers()
        if (authService?.currentSession?.isAuthenticated == true) {
            authService.signOut()
        }
        emitFeedback(AirShipLocalization.string("Your account was deleted on another device."))
        onLocalIdentityChanged()
    }

    fun startObservingNetworkStatus() {
        if (isObservingNetwork) return
        isObservingNetwork = true
        viewModelScope.launch {
            coreBridge.observeNetworkState().collect { state ->
                _uiState.update { current ->
                    current.copy(
                        networkState = state,
                        permissionItems = permissionInspector.inspectPermissions(state)
                    )
                }
            }
        }
    }

    fun navigateTo(destination: SettingsDestination) {
        _uiState.update { it.copy(destination = destination) }
    }

    fun navigateBack() {
        val nextDestination = when (_uiState.value.destination) {
            SettingsDestination.LocalNetworkDiscovery -> SettingsDestination.Permissions
            SettingsDestination.UserSettings, SettingsDestination.Permissions -> SettingsDestination.Root
            SettingsDestination.Root -> SettingsDestination.Root
        }
        _uiState.update { it.copy(destination = nextDestination) }
    }

    fun updateDeviceAlias(newAlias: String) {
        updateUsername(newAlias)
    }

    fun updateUsername(rawUsername: String) {
        when (val validation = validateAccountUsername(rawUsername)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.message)
            is ValidationOutcome.Valid -> persistUpdatedUsername(validation.normalizedValue)
        }
    }

    fun updateDeviceName(rawDeviceName: String) {
        when (val validation = validateDeviceName(rawDeviceName)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.message)
            is ValidationOutcome.Valid -> persistUpdatedDeviceName(validation.normalizedValue)
        }
    }

    fun updateEmail(rawEmail: String) {
        when (val validation = validateAccountEmail(rawEmail)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.message)
            is ValidationOutcome.Valid -> {
                val updated = _uiState.value.profile.copy(email = validation.normalizedValue)
                userAccountStore.saveProfile(updated)
                _uiState.update {
                    it.copy(profile = updated, feedbackMessage = AirShipLocalization.string("Email saved"))
                }
            }
        }
    }

    fun selectAvatarEmoji(rawEmoji: String) {
        when (val validation = validateAvatarEmoji(rawEmoji)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.message)
            is ValidationOutcome.Valid -> persistUpdatedAvatarEmoji(validation.normalizedValue)
        }
    }

    fun deleteLocalAccount() {
        viewModelScope.launch {
            userAccountStore.clearProfile()
            val resetResult = coreBridge.resetLocalIdentity()
            val freshProfile = userAccountStore.loadProfile(coreBridge.getLocalUserNameId())
            val nextFingerprint = when (resetResult) {
                is BridgeResult.Success -> resetResult.value
                is BridgeResult.Failure -> coreBridge.getLocalFingerprint()
            }
            _uiState.update {
                it.copy(
                    profile = freshProfile,
                    deviceName = coreBridge.getLocalDeviceName(),
                    certificateFingerprint = nextFingerprint,
                    feedbackMessage = AirShipLocalization.string("Local account cleared and identity regenerated")
                )
            }
            onLocalIdentityChanged()
        }
    }

    fun selectAppearanceMode(mode: AppearanceMode) {
        appearanceStore.saveAppearanceMode(mode)
        _uiState.update { it.copy(appearanceMode = mode) }
    }

    fun refreshPermissions() {
        val currentNetworkState = coreBridge.getNetworkState()
        _uiState.update {
            it.copy(
                networkState = currentNetworkState,
                permissionItems = permissionInspector.inspectPermissions(currentNetworkState)
            )
        }
    }

    fun restartLocalNetwork() {
        viewModelScope.launch {
            _uiState.update { it.copy(isRestartingNetwork = true) }
            val result = coreBridge.recoverNetworkInterface()
            val updatedState = coreBridge.getNetworkState()
            val message = when (result) {
                is BridgeResult.Success -> AirShipLocalization.string("Local network discovery restarted")
                is BridgeResult.Failure -> result.message
            }
            _uiState.update {
                it.copy(
                    isRestartingNetwork = false,
                    networkState = updatedState,
                    permissionItems = permissionInspector.inspectPermissions(updatedState),
                    feedbackMessage = message
                )
            }
        }
    }

    fun resetCertificate() {
        viewModelScope.launch {
            when (val result = coreBridge.resetLocalIdentity()) {
                is BridgeResult.Success -> {
                    _uiState.update {
                        it.copy(
                            certificateFingerprint = result.value,
                            feedbackMessage = AirShipLocalization.string("Identity certificate regenerated")
                        )
                    }
                    onLocalIdentityChanged()
                }
                is BridgeResult.Failure -> emitFeedback(result.message)
            }
        }
    }

    fun signOut() {
        val service = authService ?: return
        val activeUid = service.currentSession.currentAccount?.uid
        viewModelScope.launch {
            if (activeUid != null) {
                deviceRegistryCoordinator?.unregisterCurrentDevice(activeUid)
            }
            trustedContactsCoordinator?.revokeLocalSavedPeers()
            when (val result = service.signOut()) {
                is AuthResult.Success -> emitFeedback(AirShipLocalization.string("Signed out"))
                is AuthResult.Failure -> emitFeedback(result.error.message)
            }
        }
    }

    fun changePassword(
        currentPassword: String,
        newPassword: String,
        confirmPassword: String
    ) {
        val service = authService ?: return
        val policyCheck = AuthValidation.validateAuthPassword(newPassword, enforcePolicy = true)
        if (policyCheck is AuthResult.Failure) return emitFeedback(policyCheck.error.message)
        val confirmCheck = AuthValidation.validatePasswordConfirmation(newPassword, confirmPassword)
        if (confirmCheck is AuthResult.Failure) return emitFeedback(confirmCheck.error.message)

        viewModelScope.launch {
            when (val result = service.changePassword(currentPassword, newPassword)) {
                is AuthResult.Success -> emitFeedback(AirShipLocalization.string("Password updated"))
                is AuthResult.Failure -> emitFeedback(result.error.message)
            }
        }
    }

    fun sendPasswordResetEmail() {
        val service = authService ?: return
        val accountEmail = service.currentSession.currentAccount?.email
            ?.takeIf { it.isNotBlank() }
            ?: _uiState.value.profile.email
        val validatedEmail = AuthValidation.validateAuthEmail(accountEmail)
        if (validatedEmail is AuthResult.Failure) {
            emitFeedback(validatedEmail.error.message)
            return
        }
        val normalizedEmail = (validatedEmail as AuthResult.Success).value
        viewModelScope.launch {
            val domainCheck = emailDomainValidator.ensureDomainCanReceiveEmail(normalizedEmail)
            if (domainCheck is AuthResult.Failure) {
                emitFeedback(domainCheck.error.message)
                return@launch
            }
            when (val result = service.sendPasswordReset(normalizedEmail)) {
                is AuthResult.Success -> emitFeedback(
                    AirShipLocalization.format("Password reset email sent to %s", normalizedEmail)
                )
                is AuthResult.Failure -> emitFeedback(result.error.message)
            }
        }
    }

    fun deleteCloudAccount(currentPassword: String) {
        val service = authService ?: return
        val activeUid = service.currentSession.currentAccount?.uid ?: return
        viewModelScope.launch {
            isDeletingAccountLocally = true
            val result = try {
                service.deleteAccount(currentPassword) {
                    val contactsResult = trustedContactsCoordinator?.deleteAllContactsForAccount(activeUid)
                    if (contactsResult is TrustedContactsResult.Failure) {
                        error(contactsResult.message)
                    }
                    val devicesResult = deviceRegistryCoordinator?.deleteAllDevicesForAccount(activeUid)
                    if (devicesResult is DeviceRegistryResult.Failure) {
                        error(devicesResult.message)
                    }
                    val accountDocResult = cloudUserAccountStore?.deleteAccountDocument(activeUid)
                    if (accountDocResult is CloudUserAccountResult.Failure) {
                        error(accountDocResult.message)
                    }
                }
            } finally {
                isDeletingAccountLocally = false
            }
            when (result) {
                is AuthResult.Success -> {
                    coreBridge.setAuthenticatedSession(false)
                    deviceRegistryCoordinator?.clearLocalDeviceCache()
                    trustedContactsCoordinator?.revokeLocalSavedPeers()
                    _uiState.update {
                        it.copy(
                            authSession = AuthSessionState.SignedOut,
                            feedbackMessage = "Account deleted"
                        )
                    }
                    onLocalIdentityChanged()
                }
                is AuthResult.Failure -> emitFeedback(result.error.message)
            }
        }
    }

    fun consumeFeedback() {
        _uiState.update { it.copy(feedbackMessage = null) }
    }

    private fun persistUpdatedUsername(normalizedUsername: String) {
        val updatedProfile = _uiState.value.profile.copy(username = normalizedUsername)
        userAccountStore.saveProfile(updatedProfile)
        _uiState.update { it.copy(profile = updatedProfile, feedbackMessage = "Username saved") }
        viewModelScope.launch {
            coreBridge.updateLocalAlias(normalizedUsername)
            syncCloudUsernameIfAuthenticated(normalizedUsername, updatedProfile.email)
            syncCurrentDeviceIfAuthenticated()
            onLocalIdentityChanged()
        }
    }

    private fun persistUpdatedAvatarEmoji(normalizedEmoji: String) {
        val updatedProfile = _uiState.value.profile.copy(avatarEmoji = normalizedEmoji)
        userAccountStore.saveProfile(updatedProfile)
        _uiState.update { it.copy(profile = updatedProfile, feedbackMessage = AirShipLocalization.string("Avatar updated")) }
        viewModelScope.launch {
            coreBridge.updateLocalAvatarEmoji(normalizedEmoji)
            syncCloudAvatarEmojiIfAuthenticated(normalizedEmoji)
            syncCurrentDeviceIfAuthenticated()
            onLocalIdentityChanged()
        }
    }

    private suspend fun syncCloudProfileForSignedInAccount(account: AuthenticatedAccount) {
        val cloudStore = cloudUserAccountStore ?: return
        val result = cloudStore.fetchOrBootstrapProfile(
            account = account,
            fallbackUsername = coreBridge.getLocalDisplayAlias()
        )
        if (result !is CloudUserAccountResult.Success) return
        applyCloudProfileLocally(result.value)
    }

    private suspend fun applyCloudProfileLocally(cloudProfile: UserAccountProfile) {
        userAccountStore.saveProfile(cloudProfile)
        _uiState.update { it.copy(profile = cloudProfile) }
        if (cloudProfile.username != coreBridge.getLocalDisplayAlias()) {
            coreBridge.updateLocalAlias(cloudProfile.username)
        }
        if (cloudProfile.avatarEmoji != coreBridge.getLocalAvatarEmoji()) {
            coreBridge.updateLocalAvatarEmoji(cloudProfile.avatarEmoji)
        }
        onLocalIdentityChanged()
    }

    private suspend fun syncCloudUsernameIfAuthenticated(username: String, fallbackEmail: String) {
        val account = authService?.currentSession?.currentAccount ?: return
        val email = account.email.ifBlank { fallbackEmail }
        cloudUserAccountStore?.updateUsername(account.uid, email, username)
    }

    private suspend fun syncCloudAvatarEmojiIfAuthenticated(avatarEmoji: String) {
        val uid = authService?.currentSession?.currentAccount?.uid ?: return
        cloudUserAccountStore?.updateAvatarEmoji(uid, avatarEmoji)
    }

    private fun persistUpdatedDeviceName(normalizedDeviceName: String) {
        viewModelScope.launch {
            when (val result = coreBridge.updateLocalDeviceName(normalizedDeviceName)) {
                is BridgeResult.Success -> {
                    _uiState.update {
                        it.copy(
                            deviceName = coreBridge.getLocalDeviceName(),
                            feedbackMessage = AirShipLocalization.string("Device name saved")
                        )
                    }
                    syncCurrentDeviceIfAuthenticated()
                    onLocalIdentityChanged()
                }
                is BridgeResult.Failure -> emitFeedback(result.message)
            }
        }
    }

    private suspend fun syncCurrentDeviceIfAuthenticated() {
        val uid = authService?.currentSession?.currentAccount?.uid ?: return
        deviceRegistryCoordinator?.syncCurrentDeviceForAccount(uid)
    }

    private fun emitFeedback(message: String) {
        _uiState.update { it.copy(feedbackMessage = message) }
    }
}
