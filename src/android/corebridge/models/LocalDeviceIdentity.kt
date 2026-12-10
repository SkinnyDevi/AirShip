package com.airship.corebridge

fun resolvedPeerDeviceName(rawDeviceName: String?): String =
    rawDeviceName?.trim().orEmpty()

data class LocalDeviceIdentity(
    val userNameId: String,
    val displayAlias: String,
    val avatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
    val deviceName: String = "",
    val fingerprintHex: String,
    val publicKeyBytes: ByteArray = ByteArray(0)
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is LocalDeviceIdentity) return false
        return userNameId == other.userNameId &&
            displayAlias == other.displayAlias &&
            avatarEmoji == other.avatarEmoji &&
            deviceName == other.deviceName &&
            fingerprintHex == other.fingerprintHex &&
            publicKeyBytes.contentEquals(other.publicKeyBytes)
    }

    override fun hashCode(): Int {
        var result = userNameId.hashCode()
        result = 31 * result + displayAlias.hashCode()
        result = 31 * result + avatarEmoji.hashCode()
        result = 31 * result + deviceName.hashCode()
        result = 31 * result + fingerprintHex.hashCode()
        result = 31 * result + publicKeyBytes.contentHashCode()
        return result
    }
}
