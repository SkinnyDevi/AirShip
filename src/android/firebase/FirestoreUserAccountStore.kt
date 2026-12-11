package com.airship.firebase

import android.util.Log
import com.airship.features.auth.AuthenticatedAccount
import com.airship.features.settings.CloudUserAccountDefaults
import com.airship.features.settings.CloudUserAccountResult
import com.airship.features.settings.CloudUserAccountStore
import com.airship.features.settings.UserAccountProfile
import com.airship.features.settings.normalizeCloudEmail
import com.airship.features.settings.resolveCloudFallbackUsername
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.SetOptions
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
    private val firestore: FirebaseFirestore
) : CloudUserAccountStore {

    override suspend fun fetchOrBootstrapProfile(
        account: AuthenticatedAccount,
        fallbackUsername: String
    ): CloudUserAccountResult<UserAccountProfile> = runCatching {
        val snapshot = userDocument(account.uid).get().await()
        val profile = if (snapshot.exists()) {
            decodeCloudUserProfile(snapshot, account, fallbackUsername)
        } else {
            bootstrapUserDocument(account, fallbackUsername)
        }
        CloudUserAccountResult.Success(profile)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "fetchOrBootstrapProfile failed for uid=${account.uid}", error)
        CloudUserAccountResult.Failure(error.localizedMessage ?: "Failed to load user profile")
    }

    override suspend fun updateUsername(
        uid: String,
        email: String,
        username: String
    ): CloudUserAccountResult<Unit> = runCatching {
        val payload = buildUsernameUpdatePayload(username = username, email = email)
        userDocument(uid).set(payload, SetOptions.merge()).await()
        CloudUserAccountResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "updateUsername failed for uid=$uid", error)
        CloudUserAccountResult.Failure(error.localizedMessage ?: "Failed to update username")
    }

    override suspend fun updateAvatarEmoji(
        uid: String,
        avatarEmoji: String
    ): CloudUserAccountResult<Unit> = runCatching {
        val payload = buildAvatarEmojiUpdatePayload(avatarEmoji)
        userDocument(uid).set(payload, SetOptions.merge()).await()
        CloudUserAccountResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "updateAvatarEmoji failed for uid=$uid", error)
        CloudUserAccountResult.Failure(error.localizedMessage ?: "Failed to update avatar emoji")
    }

    override suspend fun deleteAccountDocument(uid: String): CloudUserAccountResult<Unit> = runCatching {
        userDocument(uid).delete().await()
        CloudUserAccountResult.Success(Unit)
    }.getOrElse { error ->
        Log.e("AirShipFirestore", "deleteAccountDocument failed for uid=$uid", error)
        CloudUserAccountResult.Failure(error.localizedMessage ?: "Failed to delete user document")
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
        userDocument(account.uid)
            .set(buildBootstrapUserPayload(initialProfile), SetOptions.merge())
            .await()
        return initialProfile
    }

    private fun userDocument(uid: String) = firestore
        .collection(FirestoreUserDocumentSchema.UsersCollection)
        .document(uid)
}
