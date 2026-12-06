package com.airship.features.settings

import androidx.lifecycle.ViewModel
import com.airship.corebridge.AirShipCoreBridge
import com.airship.designsystem.AppearanceMode
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class SettingsUiState(
    val deviceAlias: String = "",
    val destinationFolderPath: String = "Downloads/AirShip",
    val networkStatus: String = "Wi-Fi LAN Active",
    val certificateFingerprint: String = "",
    val appearanceMode: AppearanceMode = AppearanceMode.Auto
)

class SettingsViewModel(
    private val coreBridge: AirShipCoreBridge,
    private val appearanceStore: AppearancePreferencesStore = InMemoryAppearancePreferencesStore()
) : ViewModel() {
    private val _uiState = MutableStateFlow(
        SettingsUiState(
            deviceAlias = coreBridge.getLocalUserNameId(),
            destinationFolderPath = "Downloads/AirShip",
            networkStatus = "Wi-Fi LAN Active",
            certificateFingerprint = coreBridge.getLocalFingerprint(),
            appearanceMode = appearanceStore.loadAppearanceMode()
        )
    )
    val uiState: StateFlow<SettingsUiState> = _uiState.asStateFlow()

    fun updateDeviceAlias(newAlias: String) {
        _uiState.update { it.copy(deviceAlias = newAlias) }
    }

    fun selectAppearanceMode(mode: AppearanceMode) {
        appearanceStore.saveAppearanceMode(mode)
        _uiState.update { it.copy(appearanceMode = mode) }
    }

    fun resetCertificate() {
        _uiState.update {
            it.copy(certificateFingerprint = coreBridge.getLocalFingerprint())
        }
    }
}
