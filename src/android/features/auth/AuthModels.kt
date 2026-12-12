package com.airship.features.auth

import com.airship.designsystem.AirShipLocalization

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
    private val defaultTitle: String,
    private val defaultSubmitButtonTitle: String
) {
    SignIn("Sign In", "Sign In"),
    CreateAccount("Create Account", "Create Account");

    val title: String
        get() = AirShipLocalization.string(defaultTitle)

    val submitButtonTitle: String
        get() = AirShipLocalization.string(defaultSubmitButtonTitle)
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
    abstract val message: String

    data object EmptyEmail : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Please enter your email address.")
    }
    data object InvalidEmailFormat : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Please enter a valid email address.")
    }
    data object EmptyPassword : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Please enter a password.")
    }
    data class WeakPassword(val minimumLength: Int) : AuthError() {
        override val message: String
            get() = AirShipLocalization.format("Password must be at least %d characters.", minimumLength)
    }
    data class PasswordTooLong(val maximumLength: Int) : AuthError() {
        override val message: String
            get() = AirShipLocalization.format("Password cannot exceed %d characters.", maximumLength)
    }
    data object PasswordMissingUppercase : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Password must include at least one uppercase letter.")
    }
    data object PasswordMissingLowercase : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Password must include at least one lowercase letter.")
    }
    data object PasswordMissingNumeric : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Password must include at least one number.")
    }
    data object PasswordMissingSpecialCharacter : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Password must include at least one special character.")
    }
    data object PasswordsDoNotMatch : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Passwords do not match.")
    }
    data object EmptyUsername : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Please enter a username.")
    }
    data class UsernameTooShort(val minimumLength: Int) : AuthError() {
        override val message: String
            get() = AirShipLocalization.format("Username must be at least %d characters.", minimumLength)
    }
    data class UsernameTooLong(val maximumLength: Int) : AuthError() {
        override val message: String
            get() = AirShipLocalization.format("Username cannot exceed %d characters.", maximumLength)
    }
    data object InvalidCredentials : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Invalid email or password.")
    }
    data object AccountNotFound : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("No account found with this email address.")
    }
    data object EmailDomainNotFound : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("This email domain does not exist or cannot receive email.")
    }
    data object EmailAlreadyInUse : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("An account with this email already exists.")
    }
    data object RequiresRecentLogin : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Please sign in again before completing this action.")
    }
    data object TooManyRequests : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Too many attempts. Please wait a moment and try again.")
    }
    data object NetworkUnavailable : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("Network unavailable. Check your connection and try again.")
    }
    data object NotAuthenticated : AuthError() {
        override val message: String
            get() = AirShipLocalization.string("You must be signed in to perform this action.")
    }
    data class OperationFailed(val detail: String) : AuthError() {
        override val message: String get() = detail
    }
}

sealed class AuthResult<out T> {
    data class Success<T>(val value: T) : AuthResult<T>()
    data class Failure(val error: AuthError) : AuthResult<Nothing>()
}
