package com.airship.features.auth

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.designsystem.AirShipLocalization
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class ForgotPasswordUiState(
    val email: String = "",
    val isSubmitting: Boolean = false,
    val errorMessage: String? = null,
    val statusMessage: String? = null,
    val didSendResetEmail: Boolean = false
) {
    val canSubmit: Boolean
        get() = email.trim().isNotEmpty() && !isSubmitting
}

class ForgotPasswordViewModel(
    private val authService: AuthService,
    private val emailDomainValidator: EmailDomainValidating = AllowAllEmailDomainValidator(),
    initialEmail: String = ""
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        ForgotPasswordUiState(email = initialEmail.trim())
    )
    val uiState: StateFlow<ForgotPasswordUiState> = _uiState.asStateFlow()

    fun prepare(initialEmail: String = "") {
        val trimmedEmail = initialEmail.trim()
        _uiState.update { current ->
            current.copy(
                email = trimmedEmail.ifEmpty { current.email },
                isSubmitting = false,
                errorMessage = null,
                statusMessage = null,
                didSendResetEmail = false
            )
        }
    }

    fun updateEmail(value: String) {
        _uiState.update {
            it.copy(
                email = value,
                errorMessage = null,
                statusMessage = null,
                didSendResetEmail = false
            )
        }
    }

    fun dismissFeedback() {
        _uiState.update { it.copy(errorMessage = null, statusMessage = null) }
    }

    fun sendResetEmail() {
        val currentState = _uiState.value
        if (currentState.isSubmitting) return

        val validation = AuthValidation.validateAuthEmail(currentState.email)
        if (validation is AuthResult.Failure) {
            _uiState.update {
                it.copy(
                    didSendResetEmail = false,
                    statusMessage = null,
                    errorMessage = validation.error.message
                )
            }
            return
        }

        val normalizedEmail = (validation as AuthResult.Success).value
        viewModelScope.launch {
            _uiState.update {
                it.copy(
                    email = normalizedEmail,
                    isSubmitting = true,
                    errorMessage = null,
                    statusMessage = null
                )
            }
            val domainCheck = emailDomainValidator.ensureDomainCanReceiveEmail(normalizedEmail)
            if (domainCheck is AuthResult.Failure) {
                _uiState.update {
                    it.copy(
                        isSubmitting = false,
                        didSendResetEmail = false,
                        statusMessage = null,
                        errorMessage = domainCheck.error.message
                    )
                }
                return@launch
            }
            when (val result = authService.sendPasswordReset(normalizedEmail)) {
                is AuthResult.Success -> _uiState.update {
                    it.copy(
                        isSubmitting = false,
                        didSendResetEmail = true,
                        errorMessage = null,
                        statusMessage = AirShipLocalization.format(
                            "If an account exists for %s, a password reset link has been sent.",
                            normalizedEmail
                        )
                    )
                }
                is AuthResult.Failure -> _uiState.update {
                    it.copy(
                        isSubmitting = false,
                        didSendResetEmail = false,
                        statusMessage = null,
                        errorMessage = result.error.message
                    )
                }
            }
        }
    }
}
