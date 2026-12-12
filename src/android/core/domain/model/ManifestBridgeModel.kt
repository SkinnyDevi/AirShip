package com.airship.corebridge

data class ManifestBridgeModel(
    val identifier: String,
    val senderIdentifier: String,
    val items: List<ManifestItemBridgeModel>
) {
    val totalByteSize: Long
        get() = items.sumOf { it.byteSize }
}
