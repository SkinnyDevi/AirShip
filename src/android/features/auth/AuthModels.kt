package com.airship.features.auth

import androidx.annotation.StringRes
import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
import com.skdvcsm.airship.R

// -----------------------------------------------------------------------------
// 1. Validation Constants & Password Policy Models (iOS Parity)
// -----------------------------------------------------------------------------

object AuthValidationDefaults {
    const val MinimumPasswordLength = 8
    const val MaximumPasswordLength = 4096
    const val MinimumUsernameLength = 2
    const val MaximumUsernameLength = 32
    const val AllowedSpecialCharacters = "^$*.[]{}()?\"!@#%&/\\,><':;|_~`+=-"
}

data class PasswordRequirementStatus(
    val hasMinimumLength: Boolean,
    val hasMaximumLength: Boolean,
    val hasUppercase: Boolean,
    val hasLowercase: Boolean,
    val hasNumeric: Boolean,
    val hasSpecialCharacter: Boolean
) {
    val satisfiesAll: Boolean
        get() = hasMinimumLength &&
            hasMaximumLength &&
            hasUppercase &&
            hasLowercase &&
            hasNumeric &&
            hasSpecialCharacter
}

enum class AuthMode(
    @param:StringRes val titleRes: Int,
    @param:StringRes val submitButtonTitleRes: Int
) {
    SignIn(R.string.airship_sign_in, R.string.airship_sign_in),
    CreateAccount(R.string.airship_create_account, R.string.airship_create_account)
}

// -----------------------------------------------------------------------------
// 2. Session & Error Value Types
// -----------------------------------------------------------------------------

data class AuthenticatedAccount(
    val uid: String,
    val email: String,
    val displayName: String? = null
)

sealed class AuthSessionState {
    data object SignedOut : AuthSessionState()
    data class SignedIn(val account: AuthenticatedAccount) : AuthSessionState()

    val isAuthenticated: Boolean
        get() = this is SignedIn

    val currentAccount: AuthenticatedAccount?
        get() = (this as? SignedIn)?.account
}

sealed class AuthError {
    abstract val uiText: UiText

    data object EmptyEmail : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_please_enter_your_email_address)
    }
    data object InvalidEmailFormat : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_please_enter_a_valid_email_address)
    }
    data object EmptyPassword : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_please_enter_a_password)
    }
    data class WeakPassword(val minimumLength: Int) : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_password_must_be_at_least_num_characters, minimumLength)
    }
    data class PasswordTooLong(val maximumLength: Int) : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_password_cannot_exceed_num_characters, maximumLength)
    }
    data object PasswordMissingUppercase : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_password_must_include_at_least_one_uppercase_let)
    }
    data object PasswordMissingLowercase : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_password_must_include_at_least_one_lowercase_let)
    }
    data object PasswordMissingNumeric : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_password_must_include_at_least_one_number)
    }
    data object PasswordMissingSpecialCharacter : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_password_must_include_at_least_one_special_chara)
    }
    data object PasswordsDoNotMatch : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_passwords_do_not_match)
    }
    data object EmptyUsername : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_please_enter_a_username)
    }
    data class UsernameTooShort(val minimumLength: Int) : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_username_must_be_at_least_num_characters, minimumLength)
    }
    data class UsernameTooLong(val maximumLength: Int) : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_username_cannot_exceed_num_characters, maximumLength)
    }
    data object InvalidCredentials : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_invalid_email_or_password)
    }
    data object AccountNotFound : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_no_account_found_with_this_email_address)
    }
    data object EmailDomainNotFound : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_this_email_domain_does_not_exist_or_cannot_recei)
    }
    data object EmailAlreadyInUse : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_an_account_with_this_email_already_exists)
    }
    data object RequiresRecentLogin : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_please_sign_in_again_before_completing_this_acti)
    }
    data object TooManyRequests : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_too_many_attempts_please_wait_a_moment_and_try_a)
    }
    data object NetworkUnavailable : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_network_unavailable_check_your_connection_and_tr)
    }
    data object NotAuthenticated : AuthError() {
        override val uiText: UiText = UiText.Resource(R.string.airship_you_must_be_signed_in_to_perform_this_action)
    }
    data class OperationFailed(override val uiText: UiText) : AuthError() {
        constructor(detail: String) : this(localizeRawErrorText(detail))
    }
}

sealed class AuthResult<out T> {
    data class Success<T>(val value: T) : AuthResult<T>()
    data class Failure(val error: AuthError) : AuthResult<Nothing>()
}
