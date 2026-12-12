package com.airship.corebridge.rustcore

import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.platform.ForegroundTransferGuarding
import com.airship.corebridge.platform.NsdPeerBrowsing
import com.airship.corebridge.platform.ReceivedFileExporting
import com.airship.designsystem.AirShipLocalization
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import java.io.File
import java.util.concurrent.ConcurrentHashMap

// -----------------------------------------------------------------------------
// Transfer Session Coordinator (Coordinator Pattern — Single Responsibility)
// -----------------------------------------------------------------------------

internal class TransferSessionCoordinator(
    private val rustCore: RustCoreControlling,
    private val peerBrowser: NsdPeerBrowsing,
    private val fileExporter: ReceivedFileExporting,
    private val foregroundTransferGuard: ForegroundTransferGuarding
) {
    private val incomingPackagesFlow =
        MutableSharedFlow<IncomingPackageBridgeModel>(extraBufferCapacity = 4)
    private val incomingEventsFlow =
        MutableSharedFlow<IncomingPackageEvent>(extraBufferCapacity = 8)
    private val activeOfferItemsByPackageId =
        ConcurrentHashMap<String, Map<String, IncomingItemBridgeModel>>()

    fun observeIncomingPackages(): Flow<IncomingPackageBridgeModel> =
        incomingPackagesFlow.asSharedFlow()

    fun observeIncomingPackageEvents(): Flow<IncomingPackageEvent> =
        incomingEventsFlow.asSharedFlow()

    fun handleIncomingEvent(event: IncomingPackageEvent) {
        when (event) {
            is IncomingPackageEvent.OfferReceived -> {
                activeOfferItemsByPackageId[event.offer.packageId] =
                    event.offer.items.associateBy { it.identifier }
                incomingPackagesFlow.tryEmit(event.offer)
            }
            is IncomingPackageEvent.CancelledBySender -> {
                activeOfferItemsByPackageId.remove(event.packageId)
            }
        }
        incomingEventsFlow.tryEmit(event)
    }

    fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ) {
        if (items.isEmpty()) throw CoreBridgeError.InvalidPayload(AirShipLocalization.string("Package is empty"))
        val endpoint = peerBrowser.findPeerEndpoint(targetPeerId)
            ?: throw CoreBridgeError.PeerNotFound(targetPeerId)
        val statusText = if (items.size == 1) {
            AirShipLocalization.string("Sending 1 item...")
        } else {
            AirShipLocalization.format("Sending %d items...", items.size)
        }
        withForegroundGuard(statusText) {
            rustCore.sendPackage(endpoint.hostAddress, endpoint.port, items, onProgress)
        }
    }

    fun cancelOutgoingTransfer() {
        rustCore.cancelOutgoingTransfer()
    }

    fun downloadIncomingItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): List<IncomingItemBridgeModel> {
        val statusText = if (itemIds.size == 1) {
            AirShipLocalization.string("Receiving 1 item...")
        } else {
            AirShipLocalization.format("Receiving %d items...", itemIds.size)
        }
        return withForegroundGuard(statusText) {
            val downloaded = rustCore.downloadIncomingItems(packageId, itemIds, onProgress)
            val metadataById = activeOfferItemsByPackageId[packageId].orEmpty()
            downloaded.map { result -> exportDownloadedItem(result, metadataById[result.itemId]) }
        }
    }

    fun finishIncomingPackage(packageId: String) {
        activeOfferItemsByPackageId.remove(packageId)
        rustCore.finishIncomingPackage(packageId)
    }

    fun rejectIncomingPackage(packageId: String, reason: String) {
        activeOfferItemsByPackageId.remove(packageId)
        rustCore.rejectIncomingPackage(packageId, reason)
    }

    private inline fun <T> withForegroundGuard(statusText: String, operation: () -> T): T {
        foregroundTransferGuard.beginTransfer(statusText)
        return try {
            operation()
        } finally {
            foregroundTransferGuard.endTransfer()
        }
    }

    private fun exportDownloadedItem(
        downloaded: RustDownloadedItem,
        metadata: IncomingItemBridgeModel?
    ): IncomingItemBridgeModel {
        val itemName = metadata?.name ?: downloaded.itemId
        val mimeType = metadata?.mimeType ?: "application/octet-stream"
        val isText = metadata?.isTextSnippet == true || downloaded.textContent != null
        val stagedPath = downloaded.savedFilePath
        if (isText) {
            stagedPath?.let { runCatching { File(it).delete() } }
            val text = downloaded.textContent.orEmpty()
            return IncomingItemBridgeModel(
                identifier = downloaded.itemId,
                name = itemName,
                byteSize = metadata?.byteSize ?: text.toByteArray(Charsets.UTF_8).size.toLong(),
                mimeType = mimeType,
                isTextSnippet = true,
                textContent = text
            )
        }
        val exportedDisplayPath = stagedPath?.let { path ->
            fileExporter.exportStagedFile(File(path), itemName, mimeType)
        }
        return IncomingItemBridgeModel(
            identifier = downloaded.itemId,
            name = itemName,
            byteSize = metadata?.byteSize ?: 0L,
            mimeType = mimeType,
            isTextSnippet = false,
            savedFilePath = exportedDisplayPath
        )
    }
}
