package com.airship.corebridge

data class OutgoingAttachmentBridgeModel(
    val identifier: String,
    val name: String,
    val byteSize: Long,
    val mimeType: String,
    val contentUri: String? = null,
    val textContent: String? = null,
    val rawBytes: ByteArray? = null
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is OutgoingAttachmentBridgeModel) return false
        return identifier == other.identifier &&
            name == other.name &&
            byteSize == other.byteSize &&
            mimeType == other.mimeType &&
            contentUri == other.contentUri &&
            textContent == other.textContent &&
            rawBytes.contentEquals(other.rawBytes)
    }

    override fun hashCode(): Int {
        var result = identifier.hashCode()
        result = 31 * result + name.hashCode()
        result = 31 * result + byteSize.hashCode()
        result = 31 * result + mimeType.hashCode()
        result = 31 * result + (contentUri?.hashCode() ?: 0)
        result = 31 * result + (textContent?.hashCode() ?: 0)
        result = 31 * result + (rawBytes?.contentHashCode() ?: 0)
        return result
    }
}
