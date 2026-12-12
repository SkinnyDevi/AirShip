package com.airship.features.settings.viewmodel

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.features.auth.AuthSessionProvider
import com.airship.features.auth.AuthSessionState
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class SettingsRootUiState(
    val authSession: AuthSessionState = AuthSessionState.SignedOut,
    val appVersionDescription: String = ""
)

class SettingsRootViewModel(
    private val authSessionProvider: AuthSessionProvider,
    appVersionDescription: String
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        SettingsRootUiState(
            authSession = authSessionProvider.currentSession,
            appVersionDescription = appVersionDescription
        )
    )
    val uiState: StateFlow<SettingsRootUiState> = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            authSessionProvider.sessionFlow.collect { session ->
                _uiState.update { it.copy(authSession = session) }
            }
        }
    }
}
