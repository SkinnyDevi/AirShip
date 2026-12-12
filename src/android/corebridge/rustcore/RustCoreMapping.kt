package com.airship.corebridge.rustcore

import android.content.ContentResolver
import android.net.Uri
import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferCancellationConstants
import com.airship.corebridge.TransferProgressPhase
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import com.airship.corebridge.platform.ContentUriStreamAdapter
import com.airship.designsystem.AirShipLocalization
import uniffi.airship_ffi.FfiAirShipException
import uniffi.airship_ffi.FfiDownloadedItemResult
import uniffi.airship_ffi.FfiIncomingPackageEvent
import uniffi.airship_ffi.FfiLocalIdentity
import uniffi.airship_ffi.FfiOutgoingPayloadSource
import uniffi.airship_ffi.FfiOutgoingTransferItem
import uniffi.airship_ffi.FfiPeerInfo
import uniffi.airship_ffi.FfiTransferProgressPhase
import java.io.File

data class RustDownloadedItem(
    val itemId: String,
    val savedFilePath: String?,
    val textContent: String?
)

fun mapFfiException(error: Throwable): CoreBridgeError = when (error) {
    is CoreBridgeError -> error
    is FfiAirShipException.InitializationFailed ->
        CoreBridgeError.InitializationFailed(error.detail)
    is FfiAirShipException.PeerNotFound ->
        CoreBridgeError.PeerNotFound(error.peerIdentifier)
    is FfiAirShipException.TransferRejected ->
        CoreBridgeError.TransferRejected(error.reason)
    is FfiAirShipException.NetworkUnavailable ->
        CoreBridgeError.NetworkUnavailable(error.detail)
    is FfiAirShipException.TransferFailed ->
        CoreBridgeError.TransferFailed(error.detail)
    is FfiAirShipException.TransferCancelled ->
        CoreBridgeError.TransferCancelled()
    is FfiAirShipException.ChecksumMismatch ->
        CoreBridgeError.ChecksumMismatch(error.itemName)
    is FfiAirShipException.EmptyPayload ->
        CoreBridgeError.EmptyPayload()
    is FfiAirShipException.InvalidPayload ->
        CoreBridgeError.InvalidPayload(error.detail)
    else ->
        CoreBridgeError.TransferFailed(
            error.message ?: AirShipLocalization.string("Unexpected core bridge error")
        )
}

fun mapFfiIdentity(identity: FfiLocalIdentity): LocalDeviceIdentity = LocalDeviceIdentity(
    userNameId = identity.userNameId,
    displayAlias = identity.displayAlias,
    avatarEmoji = resolvedPeerAvatarEmoji(identity.avatarEmoji),
    deviceName = resolvedPeerDeviceName(identity.deviceName),
    fingerprintHex = identity.fingerprintHex,
    publicKeyBytes = identity.publicKeyBytes
)

fun mapFfiPeer(peer: FfiPeerInfo): PeerBridgeModel = PeerBridgeModel(
    identifier = peer.peerIdentifier,
    displayAlias = peer.displayAlias,
    fingerprintHex = peer.fingerprintHex,
    isTrusted = peer.isTrusted,
    isNearby = false,
    isSaved = true,
    avatarEmoji = resolvedPeerAvatarEmoji(peer.avatarEmoji),
    deviceName = resolvedPeerDeviceName(peer.deviceName)
)

private fun resolveOutgoingPayloadSource(
    item: OutgoingAttachmentBridgeModel,
    contentResolver: ContentResolver
): FfiOutgoingPayloadSource {
    val textPayload = item.textContent
    if (textPayload != null) {
        return FfiOutgoingPayloadSource.TextContent(textPayload)
    }
    val rawBytes = item.rawBytes
    if (rawBytes != null) {
        return FfiOutgoingPayloadSource.RawBytes(rawBytes)
    }
    val uriString = item.contentUri
        ?: throw CoreBridgeError.InvalidPayload(
            AirShipLocalization.format("Attachment '%s' has no payload source", item.name)
        )
    val parsedUri = Uri.parse(uriString)
    if (parsedUri.scheme == "file" && !parsedUri.path.isNullOrBlank()) {
        val localPath = parsedUri.path.orEmpty()
        if (File(localPath).exists()) {
            return FfiOutgoingPayloadSource.FilePath(localPath)
        }
    }
    return FfiOutgoingPayloadSource.StreamProvider(
        ContentUriStreamAdapter(contentResolver, uriString)
    )
}

fun mapOutgoingAttachment(
    item: OutgoingAttachmentBridgeModel,
    contentResolver: ContentResolver
): FfiOutgoingTransferItem = FfiOutgoingTransferItem(
    id = item.identifier,
    name = item.name,
    byteSize = item.byteSize.coerceAtLeast(0L).toULong(),
    mimeType = item.mimeType.ifBlank { "application/octet-stream" },
    isTextSnippet = item.textContent != null,
    payloadSource = resolveOutgoingPayloadSource(item, contentResolver)
)

fun mapFfiProgressPhase(phase: FfiTransferProgressPhase): TransferProgressUpdate {
    val mapped = when (phase) {
        FfiTransferProgressPhase.Connecting -> TransferProgressPhase.Connecting
        FfiTransferProgressPhase.AwaitingApproval -> TransferProgressPhase.AwaitingApproval
        is FfiTransferProgressPhase.Transferring -> TransferProgressPhase.Transferring(
            completedBytes = phase.completedBytes.toLong().coerceAtLeast(0L),
            totalBytes = phase.totalBytes.toLong().coerceAtLeast(0L)
        )
        FfiTransferProgressPhase.Completed -> TransferProgressPhase.Completed
        is FfiTransferProgressPhase.Failed -> TransferProgressPhase.Failed(phase.message)
    }
    return TransferProgressUpdate(mapped)
}

fun mapFfiIncomingEvent(event: FfiIncomingPackageEvent): IncomingPackageEvent = when (event) {
    is FfiIncomingPackageEvent.OfferReceived -> {
        val offer = event.offer
        val items = offer.items.map { item ->
            IncomingItemBridgeModel(
                identifier = item.id,
                name = item.name,
                byteSize = item.byteSize.toLong().coerceAtLeast(0L),
                mimeType = item.mimeType,
                isTextSnippet = item.isTextSnippet,
                sha256Hex = item.sha256Hex
            )
        }
        IncomingPackageEvent.OfferReceived(
            IncomingPackageBridgeModel(
                packageId = offer.packageId,
                senderAlias = offer.senderAlias,
                items = items,
                senderIdentifier = offer.senderIdentifier,
                senderFingerprintHex = offer.senderFingerprintHex
            )
        )
    }
    is FfiIncomingPackageEvent.CancelledBySender -> IncomingPackageEvent.CancelledBySender(
        packageId = event.packageId,
        reason = TransferCancellationConstants.WireCancelledBySenderMessage
    )
}

fun mapFfiDownloadedResult(result: FfiDownloadedItemResult): RustDownloadedItem =
    RustDownloadedItem(
        itemId = result.itemId,
        savedFilePath = result.savedFilePath,
        textContent = result.textContent
    )
