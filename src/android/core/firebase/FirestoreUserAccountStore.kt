package com.airship.firebase

import android.util.Log
import com.airship.designsystem.UiText
import com.airship.features.auth.AuthenticatedAccount
import com.skdvcsm.airship.R
import com.airship.features.settings.CloudUserAccountDefaults
import com.airship.features.settings.CloudUserAccountResult
import com.airship.features.settings.CloudUserAccountStore
import com.airship.features.settings.UserAccountProfile
import com.airship.features.settings.normalizeCloudEmail
import com.airship.features.settings.resolveCloudFallbackUsername
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.FirebaseFirestoreException
import com.google.firebase.firestore.SetOptions
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.tasks.await

// -----------------------------------------------------------------------------
// 1. Firestore Schema Constants
// -----------------------------------------------------------------------------

private object FirestoreUserDocumentSchema {
    const val UsersCollection = "users"
    const val UsernameField = "username"
    const val EmailField = "email"
    const val AvatarEmojiField = "avatarEmoji"
    const val CreatedAtField = "createdAt"
    const val UpdatedAtField = "updatedAt"
}

// -----------------------------------------------------------------------------
// 2. Pure Payload & Decoding Helpers
// -----------------------------------------------------------------------------

private fun decodeCloudUserProfile(
    snapshot: DocumentSnapshot,
    account: AuthenticatedAccount,
    fallbackUsername: String
): UserAccountProfile {
    val username = snapshot.getString(FirestoreUserDocumentSchema.UsernameField)
        ?.trim()?.takeIf { it.isNotEmpty() }
        ?: resolveCloudFallbackUsername(account, fallbackUsername)
    val email = snapshot.getString(FirestoreUserDocumentSchema.EmailField)
        ?.let(::normalizeCloudEmail)?.takeIf { it.isNotEmpty() }
        ?: normalizeCloudEmail(account.email)
    val avatarEmoji = snapshot.getString(FirestoreUserDocumentSchema.AvatarEmojiField)
        ?.trim()?.takeIf { it.isNotEmpty() }
        ?: CloudUserAccountDefaults.DefaultAvatarEmoji
    return UserAccountProfile(username = username, email = email, avatarEmoji = avatarEmoji)
}

private fun buildBootstrapUserPayload(profile: UserAccountProfile): Map<String, Any> = mapOf(
    FirestoreUserDocumentSchema.UsernameField to profile.username,
    FirestoreUserDocumentSchema.EmailField to normalizeCloudEmail(profile.email),
    FirestoreUserDocumentSchema.AvatarEmojiField to profile.avatarEmoji,
    FirestoreUserDocumentSchema.CreatedAtField to FieldValue.serverTimestamp(),
    FirestoreUserDocumentSchema.UpdatedAtField to FieldValue.serverTimestamp()
)

private fun buildUsernameUpdatePayload(username: String, email: String): Map<String, Any> = buildMap {
    put(FirestoreUserDocumentSchema.UsernameField, username)
    val normalizedEmail = normalizeCloudEmail(email)
    if (normalizedEmail.isNotEmpty()) {
        put(FirestoreUserDocumentSchema.EmailField, normalizedEmail)
    }
    put(FirestoreUserDocumentSchema.UpdatedAtField, FieldValue.serverTimestamp())
}

private fun buildAvatarEmojiUpdatePayload(avatarEmoji: String): Map<String, Any> = mapOf(
    FirestoreUserDocumentSchema.AvatarEmojiField to avatarEmoji,
    FirestoreUserDocumentSchema.UpdatedAtField to FieldValue.serverTimestamp()
)

// -----------------------------------------------------------------------------
// 3. Firestore User Account Store Adapter
// -----------------------------------------------------------------------------

class FirestoreUserAccountStore(
    private val firestore: FirebaseFirestore,
    private val networkGuard: FirebaseNetworkGuard = FirebaseNetworkGuard()
) : CloudUserAccountStore {

    override suspend fun fetchOrBootstrapProfile(
        account: AuthenticatedAccount,
        fallbackUsername: String
    ): CloudUserAccountResult<UserAccountProfile> = runCatching {
        val snapshot = networkGuard.runRequest {
            userDocument(account.uid).get().await()
        }
        val profile = if (snapshot.exists()) {
            decodeCloudUserProfile(snapshot, account, fallbackUsername)
        } else {
            bootstrapUserDocument(account, fallbackUsername)
        }
        CloudUserAccountResult.Success(profile)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "fetchOrBootstrapProfile failed for uid=${account.uid}", error)
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to load user profile",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_load_user_profile)
        )
        CloudUserAccountResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun updateUsername(
        uid: String,
        email: String,
        username: String
    ): CloudUserAccountResult<Unit> = runCatching {
        val payload = buildUsernameUpdatePayload(username = username, email = email)
        networkGuard.runRequest {
            userDocument(uid).set(payload, SetOptions.merge()).await()
        }
        CloudUserAccountResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "updateUsername failed for uid=$uid", error)
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to update username",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_update_username)
        )
        CloudUserAccountResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun updateAvatarEmoji(
        uid: String,
        avatarEmoji: String
    ): CloudUserAccountResult<Unit> = runCatching {
        val payload = buildAvatarEmojiUpdatePayload(avatarEmoji)
        networkGuard.runRequest {
            userDocument(uid).set(payload, SetOptions.merge()).await()
        }
        CloudUserAccountResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "updateAvatarEmoji failed for uid=$uid", error)
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to update avatar emoji",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_update_avatar_emoji)
        )
        CloudUserAccountResult.Failure(message = message, uiText = uiText)
    }

    override suspend fun deleteAccountDocument(uid: String): CloudUserAccountResult<Unit> = runCatching {
        networkGuard.runRequest {
            userDocument(uid).delete().await()
        }
        CloudUserAccountResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "deleteAccountDocument failed for uid=$uid", error)
        val (message, uiText) = resolveFirebaseFailureMessage(
            error = error,
            fallbackMessage = "Failed to delete user document",
            fallbackUiText = UiText.Resource(R.string.airship_failed_to_delete_user_document)
        )
        CloudUserAccountResult.Failure(message = message, uiText = uiText)
    }

    override fun observeAccountDeleted(uid: String): Flow<Unit> = callbackFlow {
        var hasObservedExistingDocument = false
        val registration = userDocument(uid).addSnapshotListener { snapshot, error ->
            if (error != null) {
                Log.w("AirShipFirestore", "observeAccountDeleted listener error for uid=$uid", error)
                if (error.code == FirebaseFirestoreException.Code.PERMISSION_DENIED ||
                    error.code == FirebaseFirestoreException.Code.UNAUTHENTICATED
                ) {
                    trySend(Unit)
                }
                return@addSnapshotListener
            }
            if (snapshot == null) return@addSnapshotListener
            if (snapshot.exists()) {
                hasObservedExistingDocument = true
            } else if (hasObservedExistingDocument || !snapshot.metadata.isFromCache) {
                trySend(Unit)
            }
        }
        awaitClose { registration.remove() }
    }

    private suspend fun bootstrapUserDocument(
        account: AuthenticatedAccount,
        fallbackUsername: String
    ): UserAccountProfile {
        val initialProfile = UserAccountProfile(
            username = resolveCloudFallbackUsername(account, fallbackUsername),
            email = normalizeCloudEmail(account.email),
            avatarEmoji = CloudUserAccountDefaults.DefaultAvatarEmoji
        )
        networkGuard.runRequest {
            userDocument(account.uid)
                .set(buildBootstrapUserPayload(initialProfile), SetOptions.merge())
                .await()
        }
        return initialProfile
    }

    private fun userDocument(uid: String) = firestore
        .collection(FirestoreUserDocumentSchema.UsersCollection)
        .document(uid)
}
