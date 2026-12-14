package com.airship.firebase

import com.airship.designsystem.UiText
import com.airship.features.auth.AuthError
import com.skdvcsm.airship.R
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthService
import com.airship.features.auth.AuthSessionState
import com.airship.features.auth.AuthValidationDefaults
import com.airship.features.auth.AuthenticatedAccount
import com.google.firebase.FirebaseNetworkException
import com.google.firebase.FirebaseTooManyRequestsException
import com.google.firebase.auth.EmailAuthProvider
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.auth.FirebaseAuthException
import com.google.firebase.auth.FirebaseAuthInvalidCredentialsException
import com.google.firebase.auth.FirebaseAuthInvalidUserException
import com.google.firebase.auth.FirebaseAuthRecentLoginRequiredException
import com.google.firebase.auth.FirebaseAuthUserCollisionException
import com.google.firebase.auth.FirebaseAuthWeakPasswordException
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

internal fun mapFirebaseAuthErrorCode(errorCode: String, fallbackUiText: UiText): AuthError =
    when (errorCode) {
        "ERROR_INVALID_EMAIL" -> AuthError.InvalidEmailFormat
        "ERROR_MISSING_EMAIL" -> AuthError.EmptyEmail
        "ERROR_USER_NOT_FOUND" -> AuthError.AccountNotFound
        "ERROR_WRONG_PASSWORD", "ERROR_INVALID_CREDENTIAL" -> AuthError.InvalidCredentials
        "ERROR_EMAIL_ALREADY_IN_USE" -> AuthError.EmailAlreadyInUse
        "ERROR_WEAK_PASSWORD" -> AuthError.WeakPassword(AuthValidationDefaults.MinimumPasswordLength)
        "ERROR_REQUIRES_RECENT_LOGIN" -> AuthError.RequiresRecentLogin
        "ERROR_TOO_MANY_REQUESTS" -> AuthError.TooManyRequests
        "ERROR_NETWORK_REQUEST_FAILED" -> AuthError.NetworkUnavailable
        else -> AuthError.OperationFailed(fallbackUiText)
    }

private fun mapFirebaseAuthError(error: Throwable): AuthError {
    if (isFirebaseNetworkError(error)) {
        return AuthError.NetworkUnavailable
    }
    return when (error) {
        is FirebaseNetworkException -> AuthError.NetworkUnavailable
        is FirebaseTooManyRequestsException -> AuthError.TooManyRequests
        is FirebaseAuthInvalidUserException -> AuthError.AccountNotFound
        is FirebaseAuthRecentLoginRequiredException -> AuthError.RequiresRecentLogin
        is FirebaseAuthUserCollisionException -> AuthError.EmailAlreadyInUse
        is FirebaseAuthWeakPasswordException ->
            AuthError.WeakPassword(AuthValidationDefaults.MinimumPasswordLength)
        is FirebaseAuthInvalidCredentialsException ->
            mapFirebaseAuthErrorCode(
                errorCode = error.errorCode,
                fallbackUiText = AuthError.InvalidCredentials.uiText
            )
        is FirebaseAuthException ->
            mapFirebaseAuthErrorCode(
                errorCode = error.errorCode,
                fallbackUiText = error.localizedMessage?.let(UiText::Plain)
                    ?: UiText.Resource(R.string.airship_authentication_failed)
            )
        else -> AuthError.OperationFailed(
            error.localizedMessage?.let(UiText::Plain)
                ?: UiText.Resource(R.string.airship_authentication_failed)
        )
    }
}

class FirebaseAuthAdapter(
    private val firebaseAuth: FirebaseAuth,
    private val networkGuard: FirebaseNetworkGuard = FirebaseNetworkGuard()
) : AuthService {

    private val isCreatingAccount = AtomicBoolean(false)
    private val _sessionFlow = MutableStateFlow(firebaseAuth.currentUser.toAuthSessionState())
    override val sessionFlow: StateFlow<AuthSessionState> = _sessionFlow.asStateFlow()

    private val authStateListener = FirebaseAuth.AuthStateListener { auth ->
        if (isCreatingAccount.get()) return@AuthStateListener
        _sessionFlow.value = auth.currentUser.toAuthSessionState()
    }

    init {
        firebaseAuth.useAppLanguage()
        firebaseAuth.addAuthStateListener(authStateListener)
    }

    override suspend fun signIn(email: String, password: String): AuthResult<AuthenticatedAccount> =
        runCatching {
            val result = networkGuard.runRequest {
                firebaseAuth.signInWithEmailAndPassword(email, password).await()
            }
            val account = result.user.toAuthSessionState().currentAccount
                ?: return AuthResult.Failure(AuthError.OperationFailed(UiText.Resource(R.string.airship_missing_user_session)))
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
            val account = networkGuard.runRequest {
                val result = firebaseAuth.createUserWithEmailAndPassword(email, password).await()
                val user = result.user
                    ?: return@runRequest null
                val profileUpdate = UserProfileChangeRequest.Builder()
                    .setDisplayName(username)
                    .build()
                user.updateProfile(profileUpdate).await()
                AuthenticatedAccount(user.uid, user.email ?: email, username)
            } ?: return AuthResult.Failure(
                AuthError.OperationFailed(UiText.Resource(R.string.airship_account_creation_returned_no_user))
            )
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
        firebaseAuth.useAppLanguage()
        networkGuard.runRequest {
            firebaseAuth.sendPasswordResetEmail(email).await()
        }
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun changePassword(
        currentPassword: String,
        newPassword: String
    ): AuthResult<Unit> = runCatching {
        val user = reauthenticateCurrentUser(currentPassword)
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        networkGuard.runRequest {
            user.updatePassword(newPassword).await()
        }
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun deleteAccount(
        currentPassword: String,
        onBeforeDelete: suspend () -> Unit
    ): AuthResult<Unit> = runCatching {
        val user = reauthenticateCurrentUser(currentPassword)
            ?: return AuthResult.Failure(AuthError.NotAuthenticated)
        onBeforeDelete()
        networkGuard.runRequest {
            user.delete().await()
        }
        runCatching { firebaseAuth.signOut() }
        _sessionFlow.value = AuthSessionState.SignedOut
        AuthResult.Success(Unit)
    }.getOrElse { AuthResult.Failure(mapFirebaseAuthError(it)) }

    override suspend fun verifyActiveSession(): AuthResult<Unit> {
        val user = firebaseAuth.currentUser ?: return AuthResult.Success(Unit)
        return try {
            networkGuard.runRequest {
                user.reload().await()
                user.getIdToken(true).await()
            }
            AuthResult.Success(Unit)
        } catch (error: FirebaseAuthInvalidUserException) {
            runCatching { firebaseAuth.signOut() }
            _sessionFlow.value = AuthSessionState.SignedOut
            AuthResult.Failure(AuthError.AccountNotFound)
        } catch (error: FirebaseAuthException) {
            if (error.errorCode == "ERROR_USER_NOT_FOUND" ||
                error.errorCode == "ERROR_USER_DISABLED" ||
                error.errorCode == "ERROR_USER_TOKEN_EXPIRED"
            ) {
                runCatching { firebaseAuth.signOut() }
                _sessionFlow.value = AuthSessionState.SignedOut
                AuthResult.Failure(AuthError.AccountNotFound)
            } else {
                AuthResult.Success(Unit)
            }
        } catch (_: Throwable) {
            // Keep session active when offline on local Wi-Fi LAN.
            AuthResult.Success(Unit)
        }
    }

    private suspend fun reauthenticateCurrentUser(currentPassword: String): FirebaseUser? {
        val user = firebaseAuth.currentUser ?: return null
        val email = user.email?.takeIf { it.isNotBlank() } ?: return null
        val credential = EmailAuthProvider.getCredential(email, currentPassword)
        networkGuard.runRequest {
            user.reauthenticate(credential).await()
        }
        return user
    }
}
