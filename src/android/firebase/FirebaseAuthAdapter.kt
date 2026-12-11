package com.airship.firebase

import com.airship.features.auth.AuthError
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthService
import com.airship.features.auth.AuthSessionState
import com.airship.features.auth.AuthenticatedAccount
import com.google.firebase.auth.EmailAuthProvider
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthInvalidCredentialsException
import com.google.firebase.auth.FirebaseAuthUserCollisionException
import com.google.firebase.auth.FirebaseUser
import com.google.firebase.auth.UserProfileChangeRequest
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.tasks.await

private fun FirebaseUser?.toAuthSessionState(): AuthSessionState {
    val user = this ?: return AuthSessionState.SignedOut
    return AuthSessionState.SignedIn(
        AuthenticatedAccount(
            uid = user.uid,
            email = user.email.orEmpty(),
            displayName = user.displayName
        )
    )
}

private fun mapFirebaseAuthError(error: Throwable): AuthError = when (error) {
    is FirebaseAuthInvalidCredentialsException -> AuthError.InvalidCredentials
    is FirebaseAuthUserCollisionException -> AuthError.EmailAlreadyInUse
    else -> AuthError.OperationFailed(error.localizedMessage ?: "Authentication failed.")
}

class FirebaseAuthAdapter(
    private val firebaseAuth: FirebaseAuth
) : AuthService {

    private val isCreatingAccount = AtomicBoolean(false)
    private val _sessionFlow = MutableStateFlow(firebaseAuth.currentUser.toAuthSessionState())
    override val sessionFlow: StateFlow<AuthSessionState> = _sessionFlow.asStateFlow()

    private val authStateListener = FirebaseAuth.AuthStateListener { auth ->
        if (isCreatingAccount.get()) return@AuthStateListener
        _sessionFlow.value = auth.currentUser.toAuthSessionState()
    }

    init {
        firebaseAuth.addAuthStateListener(authStateListener)
    }

    override suspend fun signIn(email: String, password: String): AuthResult<AuthenticatedAccount> =
        runCatching {
            val result = firebaseAuth.signInWithEmailAndPassword(email, password).await()
            val account = result.user.toAuthSessionState().currentAccount
                ?: return AuthResult.Failure(AuthError.OperationFailed("Missing user session."))
            _sessionFlow.value = AuthSessionState.SignedIn(account)
            AuthResult.Success(account)
        }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun createAccount(
        email: String,
        password: String,
        username: String
    ): AuthResult<AuthenticatedAccount> {
        isCreatingAccount.set(true)
        return try {
            val result = firebaseAuth.createUserWithEmailAndPassword(email, password).await()
            val user = result.user
                ?: return AuthResult.Failure(AuthError.OperationFailed("Account creation returned no user."))
            val profileUpdate = UserProfileChangeRequest.Builder()
                .setDisplayName(username)
                .build()
            user.updateProfile(profileUpdate).await()
            val account = AuthenticatedAccount(user.uid, user.email ?: email, username)
            _sessionFlow.value = AuthSessionState.SignedIn(account)
            AuthResult.Success(account)
        } catch (error: Throwable) {
            firebaseAuth.currentUser?.let { currentUser ->
                _sessionFlow.value = currentUser.toAuthSessionState()
            }
            AuthResult.Failure(mapFirebaseAuthError(error))
        } finally {
            isCreatingAccount.set(false)
        }
    }

    override suspend fun signOut(): AuthResult<Unit> = runCatching {
        firebaseAuth.signOut()
        _sessionFlow.value = AuthSessionState.SignedOut
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun sendPasswordReset(email: String): AuthResult<Unit> = runCatching {
        firebaseAuth.sendPasswordResetEmail(email).await()
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun changePassword(
        currentPassword: String,
        newPassword: String
    ): AuthResult<Unit> = runCatching {
        val user = reauthenticateCurrentUser(currentPassword)
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        user.updatePassword(newPassword).await()
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun deleteAccount(
        currentPassword: String,
        onBeforeDelete: suspend () -> Unit
    ): AuthResult<Unit> = runCatching {
        val user = reauthenticateCurrentUser(currentPassword)
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        onBeforeDelete()
        user.delete().await()
        runCatching { firebaseAuth.signOut() }
        _sessionFlow.value = AuthSessionState.SignedOut
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    private suspend fun reauthenticateCurrentUser(currentPassword: String): FirebaseUser? {
        val user = firebaseAuth.currentUser ?: return null
        val email = user.email?.takeIf { it.isNotBlank() } ?: return null
        val credential = EmailAuthProvider.getCredential(email, currentPassword)
        user.reauthenticate(credential).await()
        return user
    }
}
