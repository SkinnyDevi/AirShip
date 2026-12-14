package com.airship.features.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.NetworkInterfaceState
import com.airship.designsystem.AirShipSnackbarTone
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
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

sealed interface SettingsUndoAction {
    data class RestoreUsername(val previousUsername: String) : SettingsUndoAction
    data class RestoreDeviceName(val previousDeviceName: String) : SettingsUndoAction
    data class RestoreEmail(val previousEmail: String) : SettingsUndoAction
    data class RestoreAvatarEmoji(val previousEmoji: String) : SettingsUndoAction
}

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
    val feedbackMessage: UiText? = null,
    val feedbackTone: AirShipSnackbarTone = AirShipSnackbarTone.Info,
    val undoAction: SettingsUndoAction? = null
) {
    val deviceAlias: String get() = profile.username
    val networkStatus: UiText get() = networkState.statusText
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
            service.sessionFlow.collect { session -> handleAuthSessionUpdate(service, session) }
        }
    }

    private suspend fun handleAuthSessionUpdate(service: AuthService, session: AuthSessionState) {
        coreBridge.setAuthenticatedSession(session.isAuthenticated)
        _uiState.update { it.copy(authSession = session) }
        if (session !is AuthSessionState.SignedIn) {
            handleSignedOutSession()
            return
        }
        if (service.verifyActiveSession() is AuthResult.Failure) {
            handleRemoteAccountDeleted()
            return
        }
        syncCloudProfileForSignedInAccount(session.account)
        startObservingRemoteAccountDeletion(session.account.uid)
        deviceRegistryCoordinator?.syncCurrentDeviceForAccount(session.account.uid)
    }

    private fun handleSignedOutSession() {
        accountDeletionObserverJob?.cancel()
        accountDeletionObserverJob = null
        deviceRegistryCoordinator?.clearLocalDeviceCache()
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
        emitFeedback(UiText.Resource(R.string.airship_your_account_was_deleted_on_another_device))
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
            is ValidationOutcome.Invalid -> emitFeedback(validation.uiText, AirShipSnackbarTone.Error)
            is ValidationOutcome.Valid -> persistUpdatedUsername(validation.normalizedValue)
        }
    }

    fun updateDeviceName(rawDeviceName: String) {
        when (val validation = validateDeviceName(rawDeviceName)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.uiText, AirShipSnackbarTone.Error)
            is ValidationOutcome.Valid -> persistUpdatedDeviceName(validation.normalizedValue)
        }
    }

    fun updateEmail(rawEmail: String) {
        when (val validation = validateAccountEmail(rawEmail)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.uiText, AirShipSnackbarTone.Error)
            is ValidationOutcome.Valid -> persistUpdatedEmail(validation.normalizedValue)
        }
    }

    private fun persistUpdatedEmail(normalizedEmail: String) {
        val previousEmail = _uiState.value.profile.email
        val updated = _uiState.value.profile.copy(email = normalizedEmail)
        userAccountStore.saveProfile(updated)
        val undo = SettingsUndoAction.RestoreEmail(previousEmail).takeIf { previousEmail != normalizedEmail }
        _uiState.update {
            it.copy(
                profile = updated,
                feedbackMessage = UiText.Resource(R.string.airship_email_saved),
                feedbackTone = AirShipSnackbarTone.Success,
                undoAction = undo
            )
        }
    }

    fun selectAvatarEmoji(rawEmoji: String) {
        when (val validation = validateAvatarEmoji(rawEmoji)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.uiText, AirShipSnackbarTone.Error)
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
                    feedbackMessage = UiText.Resource(R.string.airship_local_account_cleared_and_identity_regenerated),
                    feedbackTone = AirShipSnackbarTone.Success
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
            val (message, tone) = networkRestartFeedback(result)
            _uiState.update {
                it.copy(
                    isRestartingNetwork = false,
                    networkState = updatedState,
                    permissionItems = permissionInspector.inspectPermissions(updatedState),
                    feedbackMessage = message,
                    feedbackTone = tone
                )
            }
        }
    }

    private fun networkRestartFeedback(result: BridgeResult<Unit>): Pair<UiText, AirShipSnackbarTone> =
        when (result) {
            is BridgeResult.Success ->
                UiText.Resource(R.string.airship_local_network_discovery_restarted) to AirShipSnackbarTone.Success
            is BridgeResult.Failure ->
                result.uiText to AirShipSnackbarTone.Error
        }

    fun resetCertificate() {
        viewModelScope.launch {
            when (val result = coreBridge.resetLocalIdentity()) {
                is BridgeResult.Success -> {
                    _uiState.update {
                        it.copy(
                            certificateFingerprint = result.value,
                            feedbackMessage = UiText.Resource(R.string.airship_identity_certificate_regenerated),
                            feedbackTone = AirShipSnackbarTone.Success
                        )
                    }
                    onLocalIdentityChanged()
                }
                is BridgeResult.Failure -> emitFeedback(result.uiText, AirShipSnackbarTone.Error)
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
                is AuthResult.Success -> emitFeedback(UiText.Resource(R.string.airship_signed_out), AirShipSnackbarTone.Success)
                is AuthResult.Failure -> emitFeedback(result.error.uiText, AirShipSnackbarTone.Error)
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
        if (policyCheck is AuthResult.Failure) return emitFeedback(policyCheck.error.uiText, AirShipSnackbarTone.Error)
        val confirmCheck = AuthValidation.validatePasswordConfirmation(newPassword, confirmPassword)
        if (confirmCheck is AuthResult.Failure) return emitFeedback(confirmCheck.error.uiText, AirShipSnackbarTone.Error)

        viewModelScope.launch {
            when (val result = service.changePassword(currentPassword, newPassword)) {
                is AuthResult.Success -> emitFeedback(UiText.Resource(R.string.airship_password_updated), AirShipSnackbarTone.Success)
                is AuthResult.Failure -> emitFeedback(result.error.uiText, AirShipSnackbarTone.Error)
            }
        }
    }

    fun sendPasswordResetEmail() {
        val service = authService ?: return
        val accountEmail = resolveResetAccountEmail(service)
        val validatedEmail = AuthValidation.validateAuthEmail(accountEmail)
        if (validatedEmail is AuthResult.Failure) {
            emitFeedback(validatedEmail.error.uiText, AirShipSnackbarTone.Error)
            return
        }
        val normalizedEmail = (validatedEmail as AuthResult.Success).value
        viewModelScope.launch { dispatchPasswordReset(service, normalizedEmail) }
    }

    private fun resolveResetAccountEmail(service: AuthService): String =
        service.currentSession.currentAccount?.email?.takeIf { it.isNotBlank() }
            ?: _uiState.value.profile.email

    private suspend fun dispatchPasswordReset(service: AuthService, normalizedEmail: String) {
        val domainCheck = emailDomainValidator.ensureDomainCanReceiveEmail(normalizedEmail)
        if (domainCheck is AuthResult.Failure) {
            emitFeedback(domainCheck.error.uiText, AirShipSnackbarTone.Error)
            return
        }
        when (val result = service.sendPasswordReset(normalizedEmail)) {
            is AuthResult.Success -> emitFeedback(
                UiText.Resource(R.string.airship_password_reset_email_sent_to_str_2, normalizedEmail),
                AirShipSnackbarTone.Success
            )
            is AuthResult.Failure -> emitFeedback(result.error.uiText, AirShipSnackbarTone.Error)
        }
    }

    fun deleteCloudAccount(currentPassword: String) {
        val service = authService ?: return
        val activeUid = service.currentSession.currentAccount?.uid ?: return
        viewModelScope.launch {
            isDeletingAccountLocally = true
            val result = try {
                service.deleteAccount(currentPassword) { purgeCloudAccountRecords(activeUid) }
            } finally {
                isDeletingAccountLocally = false
            }
            handleCloudAccountDeletionResult(result)
        }
    }

    private suspend fun purgeCloudAccountRecords(activeUid: String) {
        val contactsResult = trustedContactsCoordinator?.deleteAllContactsForAccount(activeUid)
        if (contactsResult is TrustedContactsResult.Failure) error(contactsResult.message)
        val devicesResult = deviceRegistryCoordinator?.deleteAllDevicesForAccount(activeUid)
        if (devicesResult is DeviceRegistryResult.Failure) error(devicesResult.message)
        val accountDocResult = cloudUserAccountStore?.deleteAccountDocument(activeUid)
        if (accountDocResult is CloudUserAccountResult.Failure) error(accountDocResult.message)
    }

    private suspend fun handleCloudAccountDeletionResult(result: AuthResult<Unit>) {
        if (result is AuthResult.Failure) {
            emitFeedback(result.error.uiText, AirShipSnackbarTone.Error)
            return
        }
        coreBridge.setAuthenticatedSession(false)
        deviceRegistryCoordinator?.clearLocalDeviceCache()
        trustedContactsCoordinator?.revokeLocalSavedPeers()
        _uiState.update {
            it.copy(
                authSession = AuthSessionState.SignedOut,
                feedbackMessage = UiText.Resource(R.string.airship_account_deleted),
                feedbackTone = AirShipSnackbarTone.Success
            )
        }
        onLocalIdentityChanged()
    }

    fun consumeFeedback() {
        _uiState.update { it.copy(feedbackMessage = null, undoAction = null) }
    }

    fun undoLastChange(action: SettingsUndoAction? = _uiState.value.undoAction) {
        val targetAction = action ?: return
        _uiState.update { it.copy(undoAction = null) }
        when (targetAction) {
            is SettingsUndoAction.RestoreUsername ->
                persistUpdatedUsername(targetAction.previousUsername, allowUndo = false)
            is SettingsUndoAction.RestoreDeviceName ->
                persistUpdatedDeviceName(targetAction.previousDeviceName, allowUndo = false)
            is SettingsUndoAction.RestoreEmail -> restorePreviousEmail(targetAction.previousEmail)
            is SettingsUndoAction.RestoreAvatarEmoji ->
                persistUpdatedAvatarEmoji(targetAction.previousEmoji, allowUndo = false)
        }
    }

    private fun restorePreviousEmail(previousEmail: String) {
        val reverted = _uiState.value.profile.copy(email = previousEmail)
        userAccountStore.saveProfile(reverted)
        _uiState.update {
            it.copy(
                profile = reverted,
                feedbackMessage = UiText.Resource(R.string.airship_change_undone),
                feedbackTone = AirShipSnackbarTone.Info,
                undoAction = null
            )
        }
    }

    private fun persistUpdatedUsername(
        normalizedUsername: String,
        allowUndo: Boolean = true
    ) {
        val previousUsername = _uiState.value.profile.username
        val updatedProfile = _uiState.value.profile.copy(username = normalizedUsername)
        val undo = if (allowUndo && previousUsername.isNotBlank() && previousUsername != normalizedUsername) {
            SettingsUndoAction.RestoreUsername(previousUsername)
        } else {
            null
        }
        viewModelScope.launch {
            val cloudResult = syncCloudUsernameIfAuthenticated(normalizedUsername, updatedProfile.email)
            if (cloudResult is CloudUserAccountResult.Failure) {
                emitFeedback(cloudResult.uiText, AirShipSnackbarTone.Error)
                return@launch
            }
            userAccountStore.saveProfile(updatedProfile)
            _uiState.update {
                it.copy(
                    profile = updatedProfile,
                    feedbackMessage = if (allowUndo) {
                        UiText.Resource(R.string.airship_username_saved)
                    } else {
                        UiText.Resource(R.string.airship_change_undone)
                    },
                    feedbackTone = if (allowUndo) AirShipSnackbarTone.Success else AirShipSnackbarTone.Info,
                    undoAction = undo
                )
            }
            coreBridge.updateLocalAlias(normalizedUsername)
            syncCurrentDeviceIfAuthenticated()
            onLocalIdentityChanged()
        }
    }

    private fun persistUpdatedAvatarEmoji(
        normalizedEmoji: String,
        allowUndo: Boolean = true
    ) {
        val previousEmoji = _uiState.value.profile.avatarEmoji
        val updatedProfile = _uiState.value.profile.copy(avatarEmoji = normalizedEmoji)
        val undo = if (allowUndo && previousEmoji != normalizedEmoji) {
            SettingsUndoAction.RestoreAvatarEmoji(previousEmoji)
        } else {
            null
        }
        viewModelScope.launch {
            val cloudResult = syncCloudAvatarEmojiIfAuthenticated(normalizedEmoji)
            if (cloudResult is CloudUserAccountResult.Failure) {
                emitFeedback(cloudResult.uiText, AirShipSnackbarTone.Error)
                return@launch
            }
            userAccountStore.saveProfile(updatedProfile)
            _uiState.update {
                it.copy(
                    profile = updatedProfile,
                    feedbackMessage = if (allowUndo) {
                        UiText.Resource(R.string.airship_avatar_updated)
                    } else {
                        UiText.Resource(R.string.airship_change_undone)
                    },
                    feedbackTone = if (allowUndo) AirShipSnackbarTone.Success else AirShipSnackbarTone.Info,
                    undoAction = undo
                )
            }
            coreBridge.updateLocalAvatarEmoji(normalizedEmoji)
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

    private suspend fun syncCloudUsernameIfAuthenticated(
        username: String,
        fallbackEmail: String
    ): CloudUserAccountResult<Unit>? {
        val account = authService?.currentSession?.currentAccount ?: return null
        val email = account.email.ifBlank { fallbackEmail }
        return cloudUserAccountStore?.updateUsername(account.uid, email, username)
    }

    private suspend fun syncCloudAvatarEmojiIfAuthenticated(
        avatarEmoji: String
    ): CloudUserAccountResult<Unit>? {
        val uid = authService?.currentSession?.currentAccount?.uid ?: return null
        return cloudUserAccountStore?.updateAvatarEmoji(uid, avatarEmoji)
    }

    private fun persistUpdatedDeviceName(
        normalizedDeviceName: String,
        allowUndo: Boolean = true
    ) {
        val previousDeviceName = _uiState.value.deviceName
        viewModelScope.launch {
            when (val result = coreBridge.updateLocalDeviceName(normalizedDeviceName)) {
                is BridgeResult.Success -> {
                    val undo = if (allowUndo && previousDeviceName.isNotBlank() && previousDeviceName != normalizedDeviceName) {
                        SettingsUndoAction.RestoreDeviceName(previousDeviceName)
                    } else {
                        null
                    }
                    _uiState.update {
                        it.copy(
                            deviceName = coreBridge.getLocalDeviceName(),
                            feedbackMessage = if (allowUndo) {
                                UiText.Resource(R.string.airship_device_name_saved)
                            } else {
                                UiText.Resource(R.string.airship_change_undone)
                            },
                            feedbackTone = if (allowUndo) AirShipSnackbarTone.Success else AirShipSnackbarTone.Info,
                            undoAction = undo
                        )
                    }
                    syncCurrentDeviceIfAuthenticated()
                    onLocalIdentityChanged()
                }
                is BridgeResult.Failure -> emitFeedback(result.uiText, AirShipSnackbarTone.Error)
            }
        }
    }

    private suspend fun syncCurrentDeviceIfAuthenticated() {
        val uid = authService?.currentSession?.currentAccount?.uid ?: return
        deviceRegistryCoordinator?.syncCurrentDeviceForAccount(uid)
    }

    private fun emitFeedback(
        message: UiText,
        tone: AirShipSnackbarTone = AirShipSnackbarTone.Info
    ) {
        _uiState.update { it.copy(feedbackMessage = message, feedbackTone = tone, undoAction = null) }
    }
}
