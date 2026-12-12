package com.airship.features.auth

import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.UUID

private data class StoredInMemoryCredentials(
    val uid: String,
    val email: String,
    val password: String,
    val displayName: String
)

class InMemoryAuthService(
    initialSession: AuthSessionState = AuthSessionState.SignedOut
) : AuthService {
    private val _sessionFlow = MutableStateFlow(initialSession)
    override val sessionFlow: StateFlow<AuthSessionState> = _sessionFlow.asStateFlow()

    private val accountsByEmail = mutableMapOf<String, StoredInMemoryCredentials>()

    init {
        val initialAccount = initialSession.currentAccount
        if (initialAccount != null) {
            accountsByEmail[initialAccount.email.lowercase()] = StoredInMemoryCredentials(
                uid = initialAccount.uid,
                email = initialAccount.email.lowercase(),
                password = "Password1!",
                displayName = initialAccount.displayName.orEmpty()
            )
        }
    }

    override suspend fun signIn(email: String, password: String): AuthResult<AuthenticatedAccount> {
        val normalized = email.trim().lowercase()
        val stored = accountsByEmail[normalized]
            ?: return AuthResult.Failure(AuthError.AccountNotFound)
        if (stored.password != password) {
            return AuthResult.Failure(AuthError.InvalidCredentials)
        }
        val account = AuthenticatedAccount(stored.uid, stored.email, stored.displayName)
        _sessionFlow.value = AuthSessionState.SignedIn(account)
        return AuthResult.Success(account)
    }

    override suspend fun createAccount(
        email: String,
        password: String,
        username: String
    ): AuthResult<AuthenticatedAccount> {
        val normalized = email.trim().lowercase()
        if (accountsByEmail.containsKey(normalized)) {
            return AuthResult.Failure(AuthError.EmailAlreadyInUse)
        }
        val uid = "local_${UUID.randomUUID().toString().take(8)}"
        val stored = StoredInMemoryCredentials(uid, normalized, password, username.trim())
        accountsByEmail[normalized] = stored
        val account = AuthenticatedAccount(uid, normalized, stored.displayName)
        _sessionFlow.value = AuthSessionState.SignedIn(account)
        return AuthResult.Success(account)
    }

    override suspend fun signOut(): AuthResult<Unit> {
        _sessionFlow.value = AuthSessionState.SignedOut
        return AuthResult.Success(Unit)
    }

    override suspend fun sendPasswordReset(email: String): AuthResult<Unit> =
        when (val validated = AuthValidation.validateAuthEmail(email)) {
            is AuthResult.Success -> {
                if (accountsByEmail.containsKey(validated.value)) {
                    AuthResult.Success(Unit)
                } else {
                    AuthResult.Failure(AuthError.AccountNotFound)
                }
            }
            is AuthResult.Failure -> validated
        }

    override suspend fun changePassword(
        currentPassword: String,
        newPassword: String
    ): AuthResult<Unit> {
        val account = currentSession.currentAccount
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        val stored = accountsByEmail[account.email.lowercase()]
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        if (stored.password != currentPassword) {
            return AuthResult.Failure(AuthError.InvalidCredentials)
        }
        val policyCheck = AuthValidation.validateAuthPassword(newPassword, enforcePolicy = true)
        if (policyCheck is AuthResult.Failure) return policyCheck
        accountsByEmail[account.email.lowercase()] = stored.copy(password = newPassword)
        return AuthResult.Success(Unit)
    }

    override suspend fun deleteAccount(
        currentPassword: String,
        onBeforeDelete: suspend () -> Unit
    ): AuthResult<Unit> {
        val account = currentSession.currentAccount
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        val stored = accountsByEmail[account.email.lowercase()]
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        if (stored.password != currentPassword) {
            return AuthResult.Failure(AuthError.InvalidCredentials)
        }
        runCatching { onBeforeDelete() }.onFailure { error ->
            return AuthResult.Failure(
                AuthError.OperationFailed(
                    error.message?.let(UiText::Plain)
                        ?: UiText.Resource(R.string.airship_failed_to_clean_up_account_data)
                )
            )
        }
        accountsByEmail.remove(account.email.lowercase())
        _sessionFlow.value = AuthSessionState.SignedOut
        return AuthResult.Success(Unit)
    }

    override suspend fun verifyActiveSession(): AuthResult<Unit> {
        val account = currentSession.currentAccount ?: return AuthResult.Success(Unit)
        if (!accountsByEmail.containsKey(account.email.lowercase())) {
            _sessionFlow.value = AuthSessionState.SignedOut
            return AuthResult.Failure(AuthError.AccountNotFound)
        }
        return AuthResult.Success(Unit)
    }

    fun simulateRemoteAccountDeletion(email: String) {
        accountsByEmail.remove(email.trim().lowercase())
    }
}
