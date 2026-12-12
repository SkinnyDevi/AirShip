package com.airship.corebridge

data class IncomingItemBridgeModel(
    val identifier: String,
    val name: String,
    val byteSize: Long,
    val mimeType: String,
    val isTextSnippet: Boolean = false,
    val textContent: String? = null,
    val savedFilePath: String? = null,
    val sha256Hex: String = ""
)

data class IncomingPackageBridgeModel(
    val packageId: String,
    val senderAlias: String,
    val items: List<IncomingItemBridgeModel>,
    val senderIdentifier: String = "",
    val senderFingerprintHex: String = ""
)

sealed class IncomingPackageEvent {
    data class OfferReceived(val offer: IncomingPackageBridgeModel) : IncomingPackageEvent()
    data class CancelledBySender(val packageId: String, val reason: String) : IncomingPackageEvent()
}
