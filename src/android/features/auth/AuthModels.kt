package com.airship.features.auth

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

enum class AuthMode(val title: String, val submitButtonTitle: String) {
    SignIn("Sign In", "Sign In"),
    CreateAccount("Create Account", "Create Account")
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

sealed class AuthError(val message: String) {
    data object EmptyEmail : AuthError("Please enter your email address.")
    data object InvalidEmailFormat : AuthError("Please enter a valid email address.")
    data object EmptyPassword : AuthError("Please enter a password.")
    data class WeakPassword(val minimumLength: Int) :
        AuthError("Password must be at least $minimumLength characters.")
    data class PasswordTooLong(val maximumLength: Int) :
        AuthError("Password cannot exceed $maximumLength characters.")
    data object PasswordMissingUppercase :
        AuthError("Password must include at least one uppercase letter.")
    data object PasswordMissingLowercase :
        AuthError("Password must include at least one lowercase letter.")
    data object PasswordMissingNumeric :
        AuthError("Password must include at least one number.")
    data object PasswordMissingSpecialCharacter :
        AuthError("Password must include at least one special character.")
    data object PasswordsDoNotMatch : AuthError("Passwords do not match.")
    data object EmptyUsername : AuthError("Please enter a username.")
    data class UsernameTooShort(val minimumLength: Int) :
        AuthError("Username must be at least $minimumLength characters.")
    data class UsernameTooLong(val maximumLength: Int) :
        AuthError("Username cannot exceed $maximumLength characters.")
    data object InvalidCredentials : AuthError("Invalid email or password.")
    data object AccountNotFound : AuthError("No account found with this email address.")
    data object EmailDomainNotFound :
        AuthError("This email domain does not exist or cannot receive email.")
    data object EmailAlreadyInUse : AuthError("An account with this email already exists.")
    data object RequiresRecentLogin :
        AuthError("Please sign in again before completing this action.")
    data object TooManyRequests :
        AuthError("Too many attempts. Please wait a moment and try again.")
    data object NetworkUnavailable :
        AuthError("Network unavailable. Check your connection and try again.")
    data object NotAuthenticated : AuthError("You must be signed in to perform this action.")
    data class OperationFailed(val detail: String) : AuthError(detail)
}

sealed class AuthResult<out T> {
    data class Success<T>(val value: T) : AuthResult<T>()
    data class Failure(val error: AuthError) : AuthResult<Nothing>()
}
