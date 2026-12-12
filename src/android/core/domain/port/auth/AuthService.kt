package com.airship.features.auth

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
