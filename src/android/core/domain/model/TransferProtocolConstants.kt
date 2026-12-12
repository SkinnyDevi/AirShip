package com.airship.corebridge

object TransferProtocolConstants {
    const val ServiceType = "_airship._tcp."
    const val ProtocolVersion = "1"
    const val TxtPeerIdKey = "id"
    const val TxtAliasKey = "alias"
    const val TxtFingerprintKey = "fp"
    const val TxtAvatarKey = "emoji"
    const val TxtVersionKey = "ver"
    const val TxtDeviceNameKey = "dev"
    const val MaxTxtDeviceNameUtf8Bytes = 64
    const val DefaultAvatarEmoji = "😊"
    const val ReceivedFolderName = "AirShip"
    const val DefaultBindHost = "0.0.0.0"
}

object TransferCancellationConstants {
    const val WireCancelledBySenderMessage = "Transfer cancelled by sender"
    const val ReceiverCancelledBySenderAlert = "The transfer was cancelled by the sender."
}

