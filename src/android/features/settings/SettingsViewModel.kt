package com.airship.features.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.designsystem.AppearanceMode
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
    val appearanceMode: AppearanceMode = AppearanceMode.Auto,
    val permissionItems: List<AppPermissionItem> = emptyList(),
    val destinationFolderPath: String = "Downloads/AirShip",
    val networkStatus: String = AppVersionDefaults.DefaultNetworkStatus,
    val certificateFingerprint: String = "",
    val appVersionDescription: String = formattedAppVersionDescription(null, null),
    val isRestartingNetwork: Boolean = false,
    val feedbackMessage: String? = null
) {
    val deviceAlias: String get() = profile.username
}

// -----------------------------------------------------------------------------
// 3. Settings ViewModel
// -----------------------------------------------------------------------------

class SettingsViewModel(
    private val coreBridge: AirShipCoreBridge,
    private val appearanceStore: AppearancePreferencesStore = InMemoryAppearancePreferencesStore(),
    private val userAccountStore: UserAccountStore = InMemoryUserAccountStore(),
    private val permissionInspector: PermissionInspector = MockPermissionInspector(),
    appVersionDescription: String = formattedAppVersionDescription(AppVersionDefaults.FallbackShortVersion, null)
) : ViewModel() {

    private val initialProfile = userAccountStore.loadProfile(coreBridge.getLocalUserNameId())

    private val _uiState = MutableStateFlow(
        SettingsUiState(
            profile = initialProfile,
            appearanceMode = appearanceStore.loadAppearanceMode(),
            permissionItems = permissionInspector.inspectPermissions(AppVersionDefaults.DefaultNetworkStatus),
            certificateFingerprint = coreBridge.getLocalFingerprint(),
            appVersionDescription = appVersionDescription
        )
    )
    val uiState: StateFlow<SettingsUiState> = _uiState.asStateFlow()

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

    fun updateEmail(rawEmail: String) {
        when (val validation = validateAccountEmail(rawEmail)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.message)
            is ValidationOutcome.Valid -> {
                val updated = _uiState.value.profile.copy(email = validation.normalizedValue)
                userAccountStore.saveProfile(updated)
                _uiState.update { it.copy(profile = updated, feedbackMessage = "Email saved") }
            }
        }
    }

    fun selectAvatarEmoji(rawEmoji: String) {
        when (val validation = validateAvatarEmoji(rawEmoji)) {
            is ValidationOutcome.Invalid -> emitFeedback(validation.message)
            is ValidationOutcome.Valid -> {
                val updated = _uiState.value.profile.copy(avatarEmoji = validation.normalizedValue)
                userAccountStore.saveProfile(updated)
                _uiState.update { it.copy(profile = updated, feedbackMessage = "Avatar updated") }
            }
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
                    certificateFingerprint = nextFingerprint,
                    feedbackMessage = "Local account cleared and identity regenerated"
                )
            }
        }
    }

    fun selectAppearanceMode(mode: AppearanceMode) {
        appearanceStore.saveAppearanceMode(mode)
        _uiState.update { it.copy(appearanceMode = mode) }
    }

    fun refreshPermissions() {
        val currentNetworkStatus = _uiState.value.networkStatus
        _uiState.update {
            it.copy(permissionItems = permissionInspector.inspectPermissions(currentNetworkStatus))
        }
    }

    fun restartLocalNetwork() {
        viewModelScope.launch {
            _uiState.update { it.copy(isRestartingNetwork = true) }
            val result = coreBridge.refreshDiscovery()
            val nextStatus = if (result is BridgeResult.Success) {
                AppVersionDefaults.DefaultNetworkStatus
            } else {
                "Reconnect Failed"
            }
            val message = when (result) {
                is BridgeResult.Success -> "Local network discovery restarted"
                is BridgeResult.Failure -> result.message
            }
            _uiState.update {
                it.copy(
                    isRestartingNetwork = false,
                    networkStatus = nextStatus,
                    permissionItems = permissionInspector.inspectPermissions(nextStatus),
                    feedbackMessage = message
                )
            }
        }
    }

    fun resetCertificate() {
        viewModelScope.launch {
            when (val result = coreBridge.resetLocalIdentity()) {
                is BridgeResult.Success -> _uiState.update {
                    it.copy(
                        certificateFingerprint = result.value,
                        feedbackMessage = "Identity certificate regenerated"
                    )
                }
                is BridgeResult.Failure -> emitFeedback(result.message)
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
            coreBridge.updateLocalDeviceAlias(normalizedUsername)
        }
    }

    private fun emitFeedback(message: String) {
        _uiState.update { it.copy(feedbackMessage = message) }
    }
}
