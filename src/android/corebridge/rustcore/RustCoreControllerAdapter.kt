package com.airship.corebridge.rustcore

import android.content.ContentResolver
import android.content.Context
import android.os.Build
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import uniffi.airship_ffi.AirShipCoreController
import java.io.File

// -----------------------------------------------------------------------------
// 1. Default Directory & Alias Helpers
// -----------------------------------------------------------------------------

fun defaultRustCoreStorageDirectory(context: Context): File =
    File(context.applicationContext.filesDir, "airship_core").apply { mkdirs() }

fun defaultRustStagingDownloadsDirectory(context: Context): File =
    File(context.applicationContext.cacheDir, "airship_received_staging").apply { mkdirs() }

fun defaultAndroidDeviceAlias(): String =
    Build.MODEL?.trim()?.takeIf { it.isNotEmpty() } ?: "Android Device"

// -----------------------------------------------------------------------------
// 2. DIP Port Interface for Rust Core Controller
// -----------------------------------------------------------------------------

interface RustCoreControlling {
    fun getLocalIdentity(): LocalDeviceIdentity
    fun updateLocalAlias(updatedAlias: String): LocalDeviceIdentity
    fun updateLocalAvatarEmoji(updatedEmoji: String): LocalDeviceIdentity
    fun updateLocalDeviceName(updatedDeviceName: String): LocalDeviceIdentity
    fun resetLocalIdentity(defaultAlias: String): LocalDeviceIdentity
    fun setAuthenticatedSession(isAuthenticated: Boolean)
    fun startListening(
        bindHost: String,
        port: Int,
        onEvent: (IncomingPackageEvent) -> Unit
    ): Int
    fun stopListening()
    fun boundListeningPort(): Int?
    fun listAllPeers(): List<PeerBridgeModel>
    fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String = ""
    )
    fun setPeerTrustStatus(peerIdentifier: String, isTrusted: Boolean)
    fun removePeer(identifier: String): Boolean
    fun sendPackage(
        host: String,
        port: Int,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    )
    fun cancelOutgoingTransfer()
    fun downloadIncomingItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): List<RustDownloadedItem>
    fun finishIncomingPackage(packageId: String)
    fun rejectIncomingPackage(packageId: String, reason: String)
}

// -----------------------------------------------------------------------------
// 3. UniFFI-Backed Production Adapter
// -----------------------------------------------------------------------------

private inline fun <T> executeMapped(operation: () -> T): T = try {
    operation()
} catch (error: Throwable) {
    throw mapFfiException(error)
}

class RustCoreControllerAdapter(
    storageDirectory: File,
    downloadsDirectory: File,
    defaultAlias: String,
    private val contentResolver: ContentResolver
) : RustCoreControlling {

    private val controller: AirShipCoreController = executeMapped {
        AirShipCoreController(
            storageDirectory = storageDirectory.absolutePath,
            downloadsDirectory = downloadsDirectory.absolutePath,
            defaultAlias = defaultAlias
        )
    }

    override fun getLocalIdentity(): LocalDeviceIdentity = executeMapped {
        mapFfiIdentity(controller.getLocalIdentity())
    }

    override fun updateLocalAlias(updatedAlias: String): LocalDeviceIdentity = executeMapped {
        mapFfiIdentity(controller.updateLocalAlias(updatedAlias))
    }

    override fun updateLocalAvatarEmoji(updatedEmoji: String): LocalDeviceIdentity = executeMapped {
        mapFfiIdentity(controller.updateLocalAvatarEmoji(updatedEmoji))
    }

    override fun updateLocalDeviceName(updatedDeviceName: String): LocalDeviceIdentity = executeMapped {
        mapFfiIdentity(controller.updateLocalDeviceName(updatedDeviceName))
    }

    override fun resetLocalIdentity(defaultAlias: String): LocalDeviceIdentity = executeMapped {
        mapFfiIdentity(controller.resetLocalIdentity(defaultAlias))
    }

    override fun setAuthenticatedSession(isAuthenticated: Boolean) {
        controller.setAuthenticatedSession(isAuthenticated)
    }

    override fun startListening(
        bindHost: String,
        port: Int,
        onEvent: (IncomingPackageEvent) -> Unit
    ): Int {
        val callback = RustIncomingEventCallbackBridge(onEvent)
        return executeMapped {
            controller.startListening(bindHost, port.toUShort(), callback).toInt()
        }
    }

    override fun stopListening() {
        executeMapped { controller.stopListening() }
    }

    override fun boundListeningPort(): Int? = executeMapped {
        controller.boundListeningPort()?.toInt()
    }

    override fun listAllPeers(): List<PeerBridgeModel> = executeMapped {
        controller.listAllPeers().map(::mapFfiPeer)
    }

    override fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String
    ) {
        executeMapped {
            controller.addPeer(identifier, alias, fingerprintHex, isTrusted, avatarEmoji, deviceName)
        }
    }

    override fun setPeerTrustStatus(peerIdentifier: String, isTrusted: Boolean) {
        executeMapped { controller.setPeerTrustStatus(peerIdentifier, isTrusted) }
    }

    override fun removePeer(identifier: String): Boolean = executeMapped {
        controller.removePeer(identifier)
    }

    override fun sendPackage(
        host: String,
        port: Int,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ) {
        val mappedItems = items.map { mapOutgoingAttachment(it, contentResolver) }
        val callback = RustTransferProgressCallbackBridge(onProgress)
        executeMapped {
            controller.sendPackage(host, port.toUShort(), mappedItems, callback)
        }
    }

    override fun cancelOutgoingTransfer() {
        controller.cancelOutgoingTransfer()
    }

    override fun downloadIncomingItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): List<RustDownloadedItem> {
        val callback = RustTransferProgressCallbackBridge(onProgress)
        return executeMapped {
            controller.downloadIncomingItems(packageId, itemIds, callback)
                .map(::mapFfiDownloadedResult)
        }
    }

    override fun finishIncomingPackage(packageId: String) {
        executeMapped { controller.finishIncomingPackage(packageId) }
    }

    override fun rejectIncomingPackage(packageId: String, reason: String) {
        executeMapped { controller.rejectIncomingPackage(packageId, reason) }
    }
}

// -----------------------------------------------------------------------------
// 4. Fallback Stub when Native Library Cannot Initialize
// -----------------------------------------------------------------------------

internal class FallbackUnavailableRustCore(
    error: Throwable,
    defaultAlias: String
) : RustCoreControlling {
    private val initializationError = mapFfiException(error)
    private val fallbackIdentity = LocalDeviceIdentity(
        userNameId = "USER_UNAVAILABLE",
        displayAlias = defaultAlias,
        fingerprintHex = "0".repeat(64)
    )

    override fun getLocalIdentity(): LocalDeviceIdentity = fallbackIdentity
    override fun updateLocalAlias(updatedAlias: String): LocalDeviceIdentity = throw initializationError
    override fun updateLocalAvatarEmoji(updatedEmoji: String): LocalDeviceIdentity = throw initializationError
    override fun updateLocalDeviceName(updatedDeviceName: String): LocalDeviceIdentity = throw initializationError
    override fun resetLocalIdentity(defaultAlias: String): LocalDeviceIdentity = throw initializationError
    override fun setAuthenticatedSession(isAuthenticated: Boolean) = Unit
    override fun startListening(bindHost: String, port: Int, onEvent: (IncomingPackageEvent) -> Unit): Int =
        throw initializationError
    override fun stopListening() = Unit
    override fun boundListeningPort(): Int? = null
    override fun listAllPeers(): List<PeerBridgeModel> = emptyList()
    override fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String
    ) = throw initializationError
    override fun setPeerTrustStatus(peerIdentifier: String, isTrusted: Boolean) = throw initializationError
    override fun removePeer(identifier: String): Boolean = throw initializationError
    override fun sendPackage(
        host: String,
        port: Int,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ) = throw initializationError
    override fun cancelOutgoingTransfer() = Unit
    override fun downloadIncomingItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): List<RustDownloadedItem> = throw initializationError
    override fun finishIncomingPackage(packageId: String) = Unit
    override fun rejectIncomingPackage(packageId: String, reason: String) = Unit
}
