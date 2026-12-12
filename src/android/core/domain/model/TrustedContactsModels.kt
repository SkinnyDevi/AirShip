package com.airship.features.auth

import com.airship.corebridge.TransferProtocolConstants
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
import kotlinx.coroutines.flow.Flow

// -----------------------------------------------------------------------------
// Trusted Contacts Cloud Sync Models & Narrow Port (Firestore Schema Parity)
// -----------------------------------------------------------------------------

data class TrustedContactRecord(
    val peerIdentifier: String,
    val displayAlias: String,
    val deviceName: String = "",
    val avatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
    val fingerprintHex: String,
    val isTrusted: Boolean = true,
    val linkedUid: String? = null
) {
    fun normalized(): TrustedContactRecord = copy(
        peerIdentifier = peerIdentifier.trim(),
        displayAlias = displayAlias.trim().ifEmpty { peerIdentifier.trim() },
        deviceName = resolvedPeerDeviceName(deviceName),
        avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji),
        fingerprintHex = fingerprintHex.trim()
    )
}

sealed class TrustedContactsResult<out T> {
    data class Success<T>(val value: T) : TrustedContactsResult<T>()
    data class Failure(
        val message: String,
        val uiText: UiText = localizeRawErrorText(message)
    ) : TrustedContactsResult<Nothing>()
}

interface TrustedContactsSyncing {
    fun observeTrustedContacts(uid: String): Flow<List<TrustedContactRecord>>
    suspend fun upsertTrustedContact(
        uid: String,
        contact: TrustedContactRecord
    ): TrustedContactsResult<Unit>
    suspend fun deleteTrustedContact(
        uid: String,
        peerIdentifier: String
    ): TrustedContactsResult<Unit>
    suspend fun deleteAllTrustedContacts(uid: String): TrustedContactsResult<Unit>
}
