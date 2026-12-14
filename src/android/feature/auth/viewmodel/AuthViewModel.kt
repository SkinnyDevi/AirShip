package com.airship.features.auth

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class AuthFormUiState(
    val mode: AuthMode = AuthMode.SignIn,
    val email: String = "",
    val password: String = "",
    val confirmPassword: String = "",
    val username: String = "",
    val isSubmitting: Boolean = false,
    val errorMessage: UiText? = null,
    val infoMessage: UiText? = null
) {
    val passwordRequirements: PasswordRequirementStatus
        get() = AuthValidation.evaluatePasswordRequirements(password)

    val doPasswordsMatch: Boolean
        get() = confirmPassword.isNotEmpty() && password == confirmPassword

    val canSubmit: Boolean
        get() {
            val hasEmail = email.trim().isNotEmpty()
            val hasPassword = password.isNotEmpty()
            if (!hasEmail || !hasPassword || isSubmitting) return false
            if (mode != AuthMode.CreateAccount) return true
            return canSubmitCreateAccount
        }

    private val canSubmitCreateAccount: Boolean
        get() {
            val hasValidUsername = AuthValidation.validateAuthUsername(username) is AuthResult.Success
            val hasValidEmail = AuthValidation.validateAuthEmail(email) is AuthResult.Success
            return hasValidUsername &&
                hasValidEmail &&
                passwordRequirements.satisfiesAll &&
                doPasswordsMatch
        }
}

class AuthViewModel(
    private val authService: AuthService,
    private val emailDomainValidator: EmailDomainValidating = AllowAllEmailDomainValidator(),
    private val onAuthenticated: (AuthenticatedAccount) -> Unit = {}
) : ViewModel() {

    private val _uiState = MutableStateFlow(AuthFormUiState())
    val uiState: StateFlow<AuthFormUiState> = _uiState.asStateFlow()

    fun selectMode(mode: AuthMode) {
        _uiState.update { it.copy(mode = mode, errorMessage = null, infoMessage = null) }
    }

    fun updateEmail(value: String) {
        _uiState.update { it.copy(email = value, errorMessage = null) }
    }

    fun updatePassword(value: String) {
        _uiState.update { it.copy(password = value, errorMessage = null) }
    }

    fun updateConfirmPassword(value: String) {
        _uiState.update { it.copy(confirmPassword = value, errorMessage = null) }
    }

    fun updateUsername(value: String) {
        _uiState.update { it.copy(username = value, errorMessage = null) }
    }

    fun resetForm() {
        _uiState.value = AuthFormUiState()
    }

    fun dismissFeedback() {
        _uiState.update { it.copy(errorMessage = null, infoMessage = null) }
    }

    fun makeForgotPasswordViewModel(): ForgotPasswordViewModel =
        ForgotPasswordViewModel(
            authService = authService,
            emailDomainValidator = emailDomainValidator,
            initialEmail = _uiState.value.email
        )

    fun submit() {
        val state = _uiState.value
        if (state.isSubmitting) return
        when (state.mode) {
            AuthMode.SignIn -> submitSignIn(state)
            AuthMode.CreateAccount -> submitCreateAccount(state)
        }
    }

    fun sendPasswordReset() {
        val validatedEmail = AuthValidation.validateAuthEmail(_uiState.value.email)
        if (validatedEmail is AuthResult.Failure) {
            setError(validatedEmail.error.uiText)
            return
        }
        val email = (validatedEmail as AuthResult.Success).value
        viewModelScope.launch {
            _uiState.update { it.copy(isSubmitting = true, errorMessage = null, infoMessage = null) }
            val domainCheck = emailDomainValidator.ensureDomainCanReceiveEmail(email)
            if (domainCheck is AuthResult.Failure) {
                _uiState.update { it.copy(isSubmitting = false, errorMessage = domainCheck.error.uiText) }
                return@launch
            }
            when (val result = authService.sendPasswordReset(email)) {
                is AuthResult.Success -> _uiState.update {
                    it.copy(
                        isSubmitting = false,
                        infoMessage = UiText.Resource(R.string.airship_password_reset_email_sent_to_str, email)
                    )
                }
                is AuthResult.Failure -> _uiState.update {
                    it.copy(isSubmitting = false, errorMessage = result.error.uiText)
                }
            }
        }
    }

    private fun submitSignIn(state: AuthFormUiState) {
        val emailResult = AuthValidation.validateAuthEmail(state.email)
        if (emailResult is AuthResult.Failure) return setError(emailResult.error.uiText)
        val passwordResult = AuthValidation.validateAuthPassword(state.password, enforcePolicy = false)
        if (passwordResult is AuthResult.Failure) return setError(passwordResult.error.uiText)

        val email = (emailResult as AuthResult.Success).value
        val password = (passwordResult as AuthResult.Success).value
        executeAuthCall(email) { authService.signIn(email, password) }
    }

    private fun submitCreateAccount(state: AuthFormUiState) {
        val usernameResult = AuthValidation.validateAuthUsername(state.username)
        if (usernameResult is AuthResult.Failure) return setError(usernameResult.error.uiText)
        val emailResult = AuthValidation.validateAuthEmail(state.email)
        if (emailResult is AuthResult.Failure) return setError(emailResult.error.uiText)
        val passwordResult = AuthValidation.validateAuthPassword(state.password, enforcePolicy = true)
        if (passwordResult is AuthResult.Failure) return setError(passwordResult.error.uiText)
        val confirmResult = AuthValidation.validatePasswordConfirmation(state.password, state.confirmPassword)
        if (confirmResult is AuthResult.Failure) return setError(confirmResult.error.uiText)

        val username = (usernameResult as AuthResult.Success).value
        val email = (emailResult as AuthResult.Success).value
        val password = (passwordResult as AuthResult.Success).value
        executeAuthCall(email) { authService.createAccount(email, password, username) }
    }

    private fun executeAuthCall(
        normalizedEmail: String,
        call: suspend () -> AuthResult<AuthenticatedAccount>
    ) {
        viewModelScope.launch {
            _uiState.update { it.copy(isSubmitting = true, errorMessage = null, infoMessage = null) }
            val domainCheck = emailDomainValidator.ensureDomainCanReceiveEmail(normalizedEmail)
            if (domainCheck is AuthResult.Failure) {
                _uiState.update {
                    it.copy(isSubmitting = false, errorMessage = domainCheck.error.uiText)
                }
                return@launch
            }
            when (val result = call()) {
                is AuthResult.Success -> {
                    _uiState.value = AuthFormUiState()
                    onAuthenticated(result.value)
                }
                is AuthResult.Failure -> _uiState.update {
                    it.copy(isSubmitting = false, errorMessage = result.error.uiText)
                }
            }
        }
    }

    private fun setError(message: UiText) {
        _uiState.update { it.copy(errorMessage = message, infoMessage = null) }
    }
}
