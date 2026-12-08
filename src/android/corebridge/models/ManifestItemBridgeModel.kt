package com.airship.corebridge

data class ManifestItemBridgeModel(
    val identifier: String,
    val itemName: String,
    val byteSize: Long,
    val mimeType: String
)
