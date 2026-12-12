package com.airship.features.settings

import com.airship.corebridge.TransferProtocolConstants
import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
import com.airship.features.auth.AuthenticatedAccount
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map

// -----------------------------------------------------------------------------
// 1. Cloud Account Sync Result & Defaults
// -----------------------------------------------------------------------------

object CloudUserAccountDefaults {
    const val DefaultAvatarEmoji = TransferProtocolConstants.DefaultAvatarEmoji
    const val FallbackUsername = "AirShipPeer"
}

sealed class CloudUserAccountResult<out T> {
    data class Success<T>(val value: T) : CloudUserAccountResult<T>()
    data class Failure(
        val message: String,
        val uiText: UiText = localizeRawErrorText(message)
    ) : CloudUserAccountResult<Nothing>()
}

// -----------------------------------------------------------------------------
// 2. Pure Normalization Helpers
// -----------------------------------------------------------------------------

fun resolveCloudFallbackUsername(
    account: AuthenticatedAccount,
    fallbackUsername: String
): String {
    val displayName = account.displayName?.trim().orEmpty()
    if (displayName.isNotEmpty()) return displayName
    val trimmedFallback = fallbackUsername.trim()
    return trimmedFallback.ifEmpty { CloudUserAccountDefaults.FallbackUsername }
}

fun normalizeCloudEmail(rawEmail: String): String = rawEmail.trim().lowercase()

// -----------------------------------------------------------------------------
// 3. Cloud Account Persistence Port (DIP / ISP)
// -----------------------------------------------------------------------------

interface CloudUserAccountStore {
    suspend fun fetchOrBootstrapProfile(
        account: AuthenticatedAccount,
        fallbackUsername: String
    ): CloudUserAccountResult<UserAccountProfile>

    suspend fun updateUsername(
        uid: String,
        email: String,
        username: String
    ): CloudUserAccountResult<Unit>

    suspend fun updateAvatarEmoji(
        uid: String,
        avatarEmoji: String
    ): CloudUserAccountResult<Unit>

    suspend fun deleteAccountDocument(uid: String): CloudUserAccountResult<Unit>

    fun observeAccountDeleted(uid: String): Flow<Unit> = emptyFlow()
}

// -----------------------------------------------------------------------------
// 4. In-Memory Implementation (Tests & Offline Fallback)
// -----------------------------------------------------------------------------

class InMemoryCloudUserAccountStore(
    initialProfiles: Map<String, UserAccountProfile> = emptyMap()
) : CloudUserAccountStore {
    private val profilesByUid = initialProfiles.toMutableMap()
    private val deletedUidEvents = MutableSharedFlow<String>(extraBufferCapacity = 4)

    fun storedProfile(uid: String): UserAccountProfile? = profilesByUid[uid]

    override fun observeAccountDeleted(uid: String): Flow<Unit> =
        deletedUidEvents.filter { it == uid }.map { }

    override suspend fun fetchOrBootstrapProfile(
        account: AuthenticatedAccount,
        fallbackUsername: String
    ): CloudUserAccountResult<UserAccountProfile> {
        val existing = profilesByUid[account.uid]
        if (existing != null) return CloudUserAccountResult.Success(existing)
        val bootstrapped = UserAccountProfile(
            username = resolveCloudFallbackUsername(account, fallbackUsername),
            email = normalizeCloudEmail(account.email),
            avatarEmoji = CloudUserAccountDefaults.DefaultAvatarEmoji
        )
        profilesByUid[account.uid] = bootstrapped
        return CloudUserAccountResult.Success(bootstrapped)
    }

    override suspend fun updateUsername(
        uid: String,
        email: String,
        username: String
    ): CloudUserAccountResult<Unit> {
        val current = profilesByUid[uid] ?: UserAccountProfile(
            username = username,
            email = normalizeCloudEmail(email),
            avatarEmoji = CloudUserAccountDefaults.DefaultAvatarEmoji
        )
        val resolvedEmail = normalizeCloudEmail(email).ifEmpty { current.email }
        profilesByUid[uid] = current.copy(username = username, email = resolvedEmail)
        return CloudUserAccountResult.Success(Unit)
    }

    override suspend fun updateAvatarEmoji(
        uid: String,
        avatarEmoji: String
    ): CloudUserAccountResult<Unit> {
        val current = profilesByUid[uid] ?: UserAccountProfile(
            username = CloudUserAccountDefaults.FallbackUsername,
            avatarEmoji = avatarEmoji
        )
        profilesByUid[uid] = current.copy(avatarEmoji = avatarEmoji)
        return CloudUserAccountResult.Success(Unit)
    }

    override suspend fun deleteAccountDocument(uid: String): CloudUserAccountResult<Unit> {
        profilesByUid.remove(uid)
        deletedUidEvents.tryEmit(uid)
        return CloudUserAccountResult.Success(Unit)
    }
}
