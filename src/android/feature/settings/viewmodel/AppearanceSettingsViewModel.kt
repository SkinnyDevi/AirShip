package com.airship.features.settings.viewmodel

import com.airship.designsystem.AppearanceMode
import com.airship.features.settings.AppearancePreferencesStore
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class AppearanceSettingsUiState(
    val appearanceMode: AppearanceMode = AppearanceMode.Auto
)

class AppearanceSettingsViewModel(
    private val appearanceStore: AppearancePreferencesStore
) {
    private val _uiState = MutableStateFlow(
        AppearanceSettingsUiState(appearanceMode = appearanceStore.loadAppearanceMode())
    )
    val uiState: StateFlow<AppearanceSettingsUiState> = _uiState.asStateFlow()

    fun selectAppearanceMode(mode: AppearanceMode) {
        appearanceStore.saveAppearanceMode(mode)
        _uiState.update { it.copy(appearanceMode = mode) }
    }
}
