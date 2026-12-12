package com.airship.features.auth

import com.airship.corebridge.TransferProtocolConstants
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText

// -----------------------------------------------------------------------------
// Device Registry & Peer Directory Domain Models (Firestore Schema Parity)
// -----------------------------------------------------------------------------

data class RegisteredDeviceRecord(
    val userNameId: String,
    val deviceName: String,
    val displayAlias: String,
    val avatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
    val fingerprintHex: String,
    val publicKeyBase64: String,
    val platform: String = "android",
    val ownerUid: String
) {
    val normalizedDeviceName: String
        get() = resolvedPeerDeviceName(deviceName)

    val normalizedAvatarEmoji: String
        get() = resolvedPeerAvatarEmoji(avatarEmoji)
}

data class PeerDirectoryEntry(
    val ownerUid: String,
    val userNameId: String,
    val displayAlias: String,
    val deviceName: String = "",
    val avatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
    val fingerprintHex: String
)

sealed class DeviceRegistryResult<out T> {
    data class Success<T>(val value: T) : DeviceRegistryResult<T>()
    data class Failure(
        val message: String,
        val uiText: UiText = localizeRawErrorText(message)
    ) : DeviceRegistryResult<Nothing>()
}
