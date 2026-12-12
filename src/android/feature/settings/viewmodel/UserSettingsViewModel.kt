package com.airship.features.settings.viewmodel

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.usecase.DeleteAccountUseCase
import com.airship.domain.usecase.SignOutUseCase
import com.airship.domain.usecase.UpdateUserProfileUseCase
import com.airship.features.auth.AuthSessionProvider
import com.airship.features.auth.AuthSessionState
import com.airship.features.settings.UserAccountProfile
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class UserSettingsUiState(
    val profile: UserAccountProfile = UserAccountProfile(username = ""),
    val deviceName: String = "",
    val authSession: AuthSessionState = AuthSessionState.SignedOut,
    val isBusy: Boolean = false,
    val errorDescription: String? = null
)

class UserSettingsViewModel(
    private val identityPort: LocalIdentityPort,
    private val authSessionProvider: AuthSessionProvider,
    private val updateUserProfileUseCase: UpdateUserProfileUseCase,
    private val signOutUseCase: SignOutUseCase,
    private val deleteAccountUseCase: DeleteAccountUseCase
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        UserSettingsUiState(
            profile = UserAccountProfile(
                username = identityPort.currentIdentity().displayAlias,
                avatarEmoji = identityPort.currentIdentity().avatarEmoji
            ),
            deviceName = identityPort.currentIdentity().deviceName,
            authSession = authSessionProvider.currentSession
        )
    )
    val uiState: StateFlow<UserSettingsUiState> = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            identityPort.identityStream.collect { identity ->
                _uiState.update {
                    it.copy(
                        profile = it.profile.copy(
                            username = identity.displayAlias,
                            avatarEmoji = identity.avatarEmoji
                        ),
                        deviceName = identity.deviceName
                    )
                }
            }
        }
        viewModelScope.launch {
            authSessionProvider.sessionFlow.collect { session ->
                _uiState.update { it.copy(authSession = session) }
            }
        }
    }

    fun updateUsername(rawUsername: String) {
        viewModelScope.launch {
            when (val result = updateUserProfileUseCase.updateUsername(rawUsername)) {
                is DomainResult.Success -> _uiState.update {
                    it.copy(profile = result.value, errorDescription = null)
                }
                is DomainResult.Failure -> _uiState.update {
                    it.copy(errorDescription = result.error.description)
                }
            }
        }
    }

    fun updateAvatarEmoji(rawEmoji: String) {
        viewModelScope.launch {
            when (val result = updateUserProfileUseCase.updateAvatarEmoji(rawEmoji)) {
                is DomainResult.Success -> _uiState.update {
                    it.copy(profile = result.value, errorDescription = null)
                }
                is DomainResult.Failure -> _uiState.update {
                    it.copy(errorDescription = result.error.description)
                }
            }
        }
    }

    fun updateDeviceName(rawDeviceName: String) {
        viewModelScope.launch {
            when (val result = updateUserProfileUseCase.updateDeviceName(rawDeviceName)) {
                is DomainResult.Success -> _uiState.update {
                    it.copy(deviceName = result.value, errorDescription = null)
                }
                is DomainResult.Failure -> _uiState.update {
                    it.copy(errorDescription = result.error.description)
                }
            }
        }
    }

    fun signOut() {
        viewModelScope.launch {
            _uiState.update { it.copy(isBusy = true, errorDescription = null) }
            val result = signOutUseCase.execute()
            _uiState.update {
                it.copy(
                    isBusy = false,
                    errorDescription = (result as? DomainResult.Failure)?.error?.description
                )
            }
        }
    }

    fun deleteAccount(reauthenticationPassword: String) {
        viewModelScope.launch {
            _uiState.update { it.copy(isBusy = true, errorDescription = null) }
            when (val result = deleteAccountUseCase.execute(reauthenticationPassword)) {
                is DomainResult.Success -> _uiState.update {
                    it.copy(profile = result.value, isBusy = false, errorDescription = null)
                }
                is DomainResult.Failure -> _uiState.update {
                    it.copy(isBusy = false, errorDescription = result.error.description)
                }
            }
        }
    }
}
