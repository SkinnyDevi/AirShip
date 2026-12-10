package com.airship.corebridge

fun resolvedPeerAvatarEmoji(rawEmoji: String?): String =
    rawEmoji?.trim()?.takeIf { it.isNotEmpty() }
        ?: TransferProtocolConstants.DefaultAvatarEmoji

fun formattedPeerSubtitle(peer: PeerBridgeModel): String {
    val trimmedDeviceName = resolvedPeerDeviceName(peer.deviceName)
    if (trimmedDeviceName.isEmpty()) return peer.identifier
    return "$trimmedDeviceName · ${peer.identifier}"
}

data class PeerBridgeModel(
    val identifier: String,
    val displayAlias: String,
    val fingerprintHex: String,
    val isTrusted: Boolean,
    val isNearby: Boolean = false,
    val isSaved: Boolean = false,
    val avatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
    val deviceName: String = "",
    val isOwnAccountDevice: Boolean = false
)
