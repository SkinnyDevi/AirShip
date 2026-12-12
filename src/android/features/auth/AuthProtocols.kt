package com.airship.features.auth

import kotlinx.coroutines.flow.StateFlow

// -----------------------------------------------------------------------------
// Narrow Auth Ports (ISP / DIP)
// -----------------------------------------------------------------------------

interface AuthSessionProvider {
    val sessionFlow: StateFlow<AuthSessionState>
    val currentSession: AuthSessionState
        get() = sessionFlow.value
}

interface EmailDomainValidating {
    suspend fun ensureDomainCanReceiveEmail(normalizedEmail: String): AuthResult<Unit>
}

class AllowAllEmailDomainValidator : EmailDomainValidating {
    override suspend fun ensureDomainCanReceiveEmail(normalizedEmail: String): AuthResult<Unit> =
        AuthResult.Success(Unit)
}

interface AuthService : AuthSessionProvider {
    suspend fun signIn(email: String, password: String): AuthResult<AuthenticatedAccount>
    suspend fun createAccount(
        email: String,
        password: String,
        username: String
    ): AuthResult<AuthenticatedAccount>
    suspend fun signOut(): AuthResult<Unit>
    suspend fun sendPasswordReset(email: String): AuthResult<Unit>
    suspend fun changePassword(
        currentPassword: String,
        newPassword: String
    ): AuthResult<Unit>
    suspend fun deleteAccount(
        currentPassword: String,
        onBeforeDelete: suspend () -> Unit = {}
    ): AuthResult<Unit>
    suspend fun verifyActiveSession(): AuthResult<Unit> = AuthResult.Success(Unit)
}
