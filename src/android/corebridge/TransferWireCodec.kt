package com.airship.corebridge

import org.json.JSONArray
import org.json.JSONObject
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.security.MessageDigest

internal object AirShipProtocolConstants {
    const val ServiceType = "_airship._tcp."
    const val ProtocolVersion = "1"
    const val MaxFramePayloadBytes = 1_048_576
    const val ChunkByteSize = 65_536
    const val SocketTimeoutMillis = 15_000
    const val TxtPeerIdKey = "id"
    const val TxtAliasKey = "alias"
    const val TxtFingerprintKey = "fp"
    const val TxtVersionKey = "ver"
}

object TransferCancellationConstants {
    const val WireCancelledBySenderMessage = "Transfer cancelled by sender"
    const val ReceiverCancelledBySenderAlert = "The transfer was cancelled by the sender."
}

internal enum class WireFrameType(val rawByte: Int) {
    ManifestOffer(0x01),
    ManifestPending(0x02),
    RequestItems(0x03),
    ItemHeader(0x04),
    ItemChunk(0x05),
    ItemComplete(0x06),
    TransferComplete(0x07),
    TransferRejected(0x08),
    TransferError(0x09);

    companion object {
        fun fromByte(rawValue: Int): WireFrameType =
            entries.firstOrNull { it.rawByte == rawValue }
                ?: throw IOException("Unknown wire frame type: $rawValue")
    }
}

internal data class WireFrame(
    val frameType: WireFrameType,
    val payloadBytes: ByteArray = ByteArray(0)
) {
    fun writeTo(output: DataOutputStream) {
        if (payloadBytes.size > AirShipProtocolConstants.MaxFramePayloadBytes) {
            throw IOException("Frame payload exceeds limit: ${payloadBytes.size}")
        }
        output.writeByte(frameType.rawByte)
        output.writeInt(payloadBytes.size)
        if (payloadBytes.isNotEmpty()) {
            output.write(payloadBytes)
        }
        output.flush()
    }

    companion object {
        fun readFrom(input: DataInputStream): WireFrame {
            val frameType = WireFrameType.fromByte(input.readUnsignedByte())
            val payloadLength = input.readInt()
            if (payloadLength < 0 || payloadLength > AirShipProtocolConstants.MaxFramePayloadBytes) {
                throw IOException("Invalid incoming frame length: $payloadLength")
            }
            val payloadBytes = ByteArray(payloadLength)
            if (payloadLength > 0) {
                input.readFully(payloadBytes)
            }
            return WireFrame(frameType = frameType, payloadBytes = payloadBytes)
        }
    }
}

internal data class WireManifestItem(
    val id: String,
    val name: String,
    val byteSize: Long,
    val mimeType: String,
    val isTextSnippet: Boolean,
    val sha256Hex: String
)

internal data class WirePackageManifest(
    val packageId: String,
    val senderId: String,
    val senderAlias: String,
    val senderFingerprint: String,
    val items: List<WireManifestItem>
)

internal fun computeSha256Hex(bytes: ByteArray): String {
    val digestBytes = MessageDigest.getInstance("SHA-256").digest(bytes)
    return digestBytes.joinToString(separator = "") { byte -> "%02x".format(byte) }
}

internal fun encodeManifestOfferFrame(manifest: WirePackageManifest): WireFrame {
    val itemsArray = JSONArray()
    manifest.items.forEach { item ->
        itemsArray.put(
            JSONObject()
                .put("id", item.id)
                .put("name", item.name)
                .put("byteSize", item.byteSize)
                .put("mimeType", item.mimeType)
                .put("isTextSnippet", item.isTextSnippet)
                .put("sha256Hex", item.sha256Hex)
        )
    }
    val payloadJson = JSONObject()
        .put("packageId", manifest.packageId)
        .put("senderId", manifest.senderId)
        .put("senderAlias", manifest.senderAlias)
        .put("senderFingerprint", manifest.senderFingerprint)
        .put("items", itemsArray)
    return WireFrame(WireFrameType.ManifestOffer, payloadJson.toString().toByteArray(Charsets.UTF_8))
}

internal fun decodeManifestOfferFrame(frame: WireFrame): WirePackageManifest {
    val json = JSONObject(String(frame.payloadBytes, Charsets.UTF_8))
    val itemsArray = json.getJSONArray("items")
    val parsedItems = buildList(itemsArray.length()) {
        for (index in 0 until itemsArray.length()) {
            val itemJson = itemsArray.getJSONObject(index)
            add(
                WireManifestItem(
                    id = itemJson.getString("id"),
                    name = itemJson.getString("name"),
                    byteSize = itemJson.getLong("byteSize"),
                    mimeType = itemJson.optString("mimeType", "application/octet-stream"),
                    isTextSnippet = itemJson.optBoolean("isTextSnippet", false),
                    sha256Hex = itemJson.optString("sha256Hex", "")
                )
            )
        }
    }
    return WirePackageManifest(
        packageId = json.getString("packageId"),
        senderId = json.getString("senderId"),
        senderAlias = json.optString("senderAlias", json.getString("senderId")),
        senderFingerprint = json.optString("senderFingerprint", ""),
        items = parsedItems
    )
}

internal fun encodeRequestItemsFrame(itemIds: List<String>): WireFrame {
    val idsArray = JSONArray()
    itemIds.forEach { idsArray.put(it) }
    val json = JSONObject().put("itemIds", idsArray)
    return WireFrame(WireFrameType.RequestItems, json.toString().toByteArray(Charsets.UTF_8))
}

internal fun decodeRequestedItemIds(frame: WireFrame): List<String> {
    val json = JSONObject(String(frame.payloadBytes, Charsets.UTF_8))
    val idsArray = json.getJSONArray("itemIds")
    return List(idsArray.length()) { index -> idsArray.getString(index) }
}

internal fun encodeItemHeaderFrame(item: WireManifestItem): WireFrame {
    val json = JSONObject()
        .put("itemId", item.id)
        .put("byteSize", item.byteSize)
        .put("sha256Hex", item.sha256Hex)
    return WireFrame(WireFrameType.ItemHeader, json.toString().toByteArray(Charsets.UTF_8))
}

internal fun encodeItemCompleteFrame(itemId: String): WireFrame {
    val json = JSONObject().put("itemId", itemId)
    return WireFrame(WireFrameType.ItemComplete, json.toString().toByteArray(Charsets.UTF_8))
}

internal fun encodeReasonFrame(frameType: WireFrameType, reason: String): WireFrame {
    val json = JSONObject().put("reason", reason)
    return WireFrame(frameType, json.toString().toByteArray(Charsets.UTF_8))
}

internal fun decodeReasonMessage(frame: WireFrame): String {
    if (frame.payloadBytes.isEmpty()) return ""
    return runCatching {
        JSONObject(String(frame.payloadBytes, Charsets.UTF_8)).optString("reason", "")
    }.getOrDefault("")
}
