package com.airship.features.auth

// -----------------------------------------------------------------------------
// Pure Auth Input & Password Policy Validators (100% iOS Parity)
// -----------------------------------------------------------------------------

private fun isValidNormalizedEmail(normalizedEmail: String): Boolean {
    if (normalizedEmail.any { it.isWhitespace() }) return false
    val parts = normalizedEmail.split('@')
    if (parts.size != 2 || parts[0].isEmpty()) return false
    val domainLabels = parts[1].split('.')
    if (domainLabels.size < 2 || domainLabels.any { it.isEmpty() }) return false
    return domainLabels.last().length >= 2
}

private fun firstLengthFailure(status: PasswordRequirementStatus): AuthError? {
    if (!status.hasMinimumLength) {
        return AuthError.WeakPassword(AuthValidationDefaults.MinimumPasswordLength)
    }
    if (!status.hasMaximumLength) {
        return AuthError.PasswordTooLong(AuthValidationDefaults.MaximumPasswordLength)
    }
    return null
}

private fun firstCharacterClassFailure(status: PasswordRequirementStatus): AuthError? = when {
    !status.hasUppercase -> AuthError.PasswordMissingUppercase
    !status.hasLowercase -> AuthError.PasswordMissingLowercase
    !status.hasNumeric -> AuthError.PasswordMissingNumeric
    !status.hasSpecialCharacter -> AuthError.PasswordMissingSpecialCharacter
    else -> null
}

object AuthValidation {
    private val specialCharacterSet: Set<Char> =
        AuthValidationDefaults.AllowedSpecialCharacters.toSet()

    fun validateAuthEmail(rawEmail: String): AuthResult<String> {
        val normalized = rawEmail.trim().lowercase()
        if (normalized.isEmpty()) return AuthResult.Failure(AuthError.EmptyEmail)
        if (!isValidNormalizedEmail(normalized)) {
            return AuthResult.Failure(AuthError.InvalidEmailFormat)
        }
        return AuthResult.Success(normalized)
    }

    fun evaluatePasswordRequirements(rawPassword: String): PasswordRequirementStatus =
        PasswordRequirementStatus(
            hasMinimumLength = rawPassword.length >= AuthValidationDefaults.MinimumPasswordLength,
            hasMaximumLength = rawPassword.length <= AuthValidationDefaults.MaximumPasswordLength,
            hasUppercase = rawPassword.any { it.isUpperCase() },
            hasLowercase = rawPassword.any { it.isLowerCase() },
            hasNumeric = rawPassword.any { it in '0'..'9' },
            hasSpecialCharacter = rawPassword.any { it in specialCharacterSet }
        )

    fun validateAuthPassword(
        rawPassword: String,
        enforcePolicy: Boolean = true
    ): AuthResult<String> {
        if (rawPassword.isEmpty()) return AuthResult.Failure(AuthError.EmptyPassword)
        if (!enforcePolicy) return AuthResult.Success(rawPassword)
        val requirements = evaluatePasswordRequirements(rawPassword)
        val failure = firstLengthFailure(requirements) ?: firstCharacterClassFailure(requirements)
        return if (failure != null) AuthResult.Failure(failure) else AuthResult.Success(rawPassword)
    }

    fun validatePasswordConfirmation(
        password: String,
        confirmation: String
    ): AuthResult<Unit> = if (password == confirmation) {
        AuthResult.Success(Unit)
    } else {
        AuthResult.Failure(AuthError.PasswordsDoNotMatch)
    }

    fun validateAuthUsername(rawUsername: String): AuthResult<String> {
        val trimmed = rawUsername.trim()
        if (trimmed.isEmpty()) return AuthResult.Failure(AuthError.EmptyUsername)
        if (trimmed.length < AuthValidationDefaults.MinimumUsernameLength) {
            return AuthResult.Failure(AuthError.UsernameTooShort(AuthValidationDefaults.MinimumUsernameLength))
        }
        if (trimmed.length > AuthValidationDefaults.MaximumUsernameLength) {
            return AuthResult.Failure(AuthError.UsernameTooLong(AuthValidationDefaults.MaximumUsernameLength))
        }
        return AuthResult.Success(trimmed)
    }
}
