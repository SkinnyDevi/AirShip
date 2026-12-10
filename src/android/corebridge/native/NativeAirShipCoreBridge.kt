package com.airship.corebridge.nativelegacy

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.AndroidWifiConnectivityMonitor
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.NetworkInterfaceRecoveryWorker
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.NetworkRecoveryTransport
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferCancellationConstants
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.platform.defaultAndroidDeviceName
import com.airship.corebridge.resolvedPeerDeviceName
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.EOFException
import java.io.File
import java.io.FileOutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.util.UUID

private sealed class IncomingDecision {
    data class Accept(
        val itemIds: List<String>,
        val resultDeferred: CompletableDeferred<BridgeResult<List<IncomingItemBridgeModel>>>
    ) : IncomingDecision()

    data object Decline : IncomingDecision()
    data class CancelledBySender(val reason: String) : IncomingDecision()
}

private data class ActiveIncomingOffer(
    val manifest: WirePackageManifest,
    val decisionDeferred: CompletableDeferred<IncomingDecision>
)

private data class ActiveOutgoingTransfer(
    val socket: Socket,
    val output: DataOutputStream
)

private fun loadOrCreateLocalIdentity(context: Context): Triple<String, String, String> {
    val prefs = context.getSharedPreferences("airship_identity", Context.MODE_PRIVATE)
    val existingId = prefs.getString("user_name_id", null)
    val existingFingerprint = prefs.getString("fingerprint_hex", null)
    val alias = prefs.getString("display_alias", null) ?: Build.MODEL.ifBlank { "Android Device" }
    if (existingId != null && existingFingerprint != null) {
        return Triple(existingId, alias, existingFingerprint)
    }
    val generatedSuffix = UUID.randomUUID().toString().replace("-", "").take(6).uppercase()
    val newId = "USER_ANDROID_$generatedSuffix"
    val newFingerprint = computeSha256Hex(UUID.randomUUID().toString().toByteArray(Charsets.UTF_8))
    prefs.edit()
        .putString("user_name_id", newId)
        .putString("display_alias", alias)
        .putString("fingerprint_hex", newFingerprint)
        .apply()
    return Triple(newId, alias, newFingerprint)
}

private fun saveLocalAliasPreference(context: Context, alias: String) {
    val prefs = context.getSharedPreferences("airship_identity", Context.MODE_PRIVATE)
    prefs.edit().putString("display_alias", alias).apply()
}

private fun regenerateLocalIdentityPreference(context: Context): Triple<String, String, String> {
    val prefs = context.getSharedPreferences("airship_identity", Context.MODE_PRIVATE)
    val alias = prefs.getString("display_alias", null) ?: Build.MODEL.ifBlank { "Android Device" }
    val generatedSuffix = UUID.randomUUID().toString().replace("-", "").take(6).uppercase()
    val newId = "USER_ANDROID_$generatedSuffix"
    val newFingerprint = computeSha256Hex(UUID.randomUUID().toString().toByteArray(Charsets.UTF_8))
    prefs.edit()
        .putString("user_name_id", newId)
        .putString("display_alias", alias)
        .putString("fingerprint_hex", newFingerprint)
        .apply()
    return Triple(newId, alias, newFingerprint)
}

private const val RECEIVED_FOLDER_NAME = "AirShip"
private const val PENDING_OFFER_POLL_TIMEOUT_MILLIS = 250

private fun friendlyTransferErrorMessage(error: Throwable, fallback: String): String {
    val rawMessage = error.message.orEmpty()
    val isSocketDisconnect = error is EOFException ||
        rawMessage.contains("Broken pipe", ignoreCase = true) ||
        rawMessage.contains("Connection reset", ignoreCase = true) ||
        rawMessage.contains("Socket closed", ignoreCase = true)
    if (isSocketDisconnect) return "Connection lost with peer. Please try again."
    return rawMessage.ifBlank { fallback }
}

private fun sanitizeReceivedFileName(rawName: String): String =
    rawName.replace(Regex("[^A-Za-z0-9._-]"), "_").ifBlank { "airship_file" }

private fun persistFileToPublicAirShipFolder(
    context: Context,
    rawFileName: String,
    mimeType: String,
    payloadBytes: ByteArray
): String {
    val safeName = sanitizeReceivedFileName(rawFileName)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, safeName)
            put(MediaStore.Downloads.MIME_TYPE, mimeType.ifBlank { "application/octet-stream" })
            put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/$RECEIVED_FOLDER_NAME")
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val resolver = context.contentResolver
        val insertedUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
        if (insertedUri != null) {
            resolver.openOutputStream(insertedUri)?.use { it.write(payloadBytes) }
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(insertedUri, values, null, null)
            return "Downloads/$RECEIVED_FOLDER_NAME/$safeName"
        }
    }
    @Suppress("DEPRECATION")
    val legacyDownloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
    val targetDir = File(legacyDownloadsDir, RECEIVED_FOLDER_NAME).apply { mkdirs() }
    val targetFile = File(targetDir, safeName)
    FileOutputStream(targetFile).use { it.write(payloadBytes) }
    return "Downloads/$RECEIVED_FOLDER_NAME/$safeName"
}

class NativeAirShipCoreBridge(
    private val appContext: Context
) : AirShipCoreBridge {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val localIdentity = loadOrCreateLocalIdentity(appContext)
    @Volatile
    private var localUserNameId = localIdentity.first
    @Volatile
    private var localDisplayAlias = localIdentity.second
    @Volatile
    private var localDeviceName = defaultAndroidDeviceName()
    @Volatile
    private var localFingerprint = localIdentity.third

    @Volatile
    private var nsdDiscovery = createNsdDiscovery()
    private val storedPeersFlow = MutableStateFlow<Map<String, PeerBridgeModel>>(emptyMap())
    private val incomingPackagesFlow = MutableSharedFlow<IncomingPackageBridgeModel>(extraBufferCapacity = 4)
    private val incomingEventsFlow = MutableSharedFlow<IncomingPackageEvent>(extraBufferCapacity = 8)

    @Volatile
    private var serverSocket: ServerSocket? = null

    @Volatile
    private var activeOffer: ActiveIncomingOffer? = null

    @Volatile
    private var activeOutgoing: ActiveOutgoingTransfer? = null

    private val recoveryWorker = NetworkInterfaceRecoveryWorker(
        transport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> = startTransportInternal()
            override suspend fun stopTransport() = stopTransportInternal()
        },
        scope = scope
    )

    private val wifiMonitor = AndroidWifiConnectivityMonitor(
        context = appContext,
        onWifiAvailable = { scope.launch { recoveryWorker.handleWifiAvailable() } },
        onWifiLinkChanged = { scope.launch { recoveryWorker.handleWifiLinkChanged() } },
        onWifiLost = { scope.launch { recoveryWorker.handleWifiLost() } }
    )

    private fun createNsdDiscovery(): NsdPeerDiscovery = NsdPeerDiscovery(
        context = appContext,
        localPeerId = localUserNameId,
        localAlias = localDisplayAlias,
        localFingerprint = localFingerprint,
        onTransportFailure = { reason, isRecoverable ->
            recoveryWorker.handleTransportFailure(reason, isRecoverable)
        }
    )

    override fun getLocalUserNameId(): String = localUserNameId

    override fun getLocalDisplayAlias(): String = localDisplayAlias

    override fun getLocalDeviceName(): String = localDeviceName

    override fun getLocalFingerprint(): String = localFingerprint

    override fun getNetworkState(): NetworkInterfaceState = recoveryWorker.stateFlow.value

    override fun observeNetworkState(): Flow<NetworkInterfaceState> = recoveryWorker.stateFlow

    override suspend fun startBroadcasting(): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        wifiMonitor.startObserving()
        if (!wifiMonitor.hasActiveWifi()) {
            recoveryWorker.start()
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Success(Unit)
        }
        recoveryWorker.start()
    }

    override suspend fun stopBroadcasting(): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        wifiMonitor.stopObserving()
        recoveryWorker.stop()
        BridgeResult.Success(Unit)
    }

    override suspend fun refreshDiscovery(): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        if (!wifiMonitor.hasActiveWifi()) {
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Failure("Wi-Fi is not connected")
        }
        runCatching {
            if (serverSocket == null || !recoveryWorker.stateFlow.value.isHealthy) {
                recoveryWorker.triggerManualRecovery()
            } else {
                nsdDiscovery.refresh()
                BridgeResult.Success(Unit)
            }
        }.getOrElse { BridgeResult.Failure(it.message ?: "Failed to refresh discovery") }
    }

    override suspend fun recoverNetworkInterface(): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        wifiMonitor.startObserving()
        if (!wifiMonitor.hasActiveWifi()) {
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Failure("Wi-Fi is turned off. Connect to a Wi-Fi network first.")
        }
        recoveryWorker.triggerManualRecovery()
    }

    override suspend fun handleAppForegrounded(): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        wifiMonitor.startObserving()
        if (!wifiMonitor.hasActiveWifi()) {
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Success(Unit)
        }
        if (serverSocket == null || serverSocket?.isClosed == true) {
            return@withContext recoveryWorker.triggerManualRecovery()
        }
        recoveryWorker.handleAppForegrounded()
    }

    private fun startTransportInternal(): BridgeResult<Unit> = runCatching {
        if (serverSocket == null || serverSocket?.isClosed == true) {
            val boundServer = ServerSocket(0)
            serverSocket = boundServer
            nsdDiscovery.start(boundServer.localPort)
            launchAcceptLoop(boundServer)
        }
        BridgeResult.Success(Unit)
    }.getOrElse { BridgeResult.Failure(it.message ?: "Failed to start local network") }

    private fun stopTransportInternal() {
        nsdDiscovery.stop()
        runCatching { serverSocket?.close() }
        serverSocket = null
    }

    override fun observePeers(): Flow<List<PeerBridgeModel>> =
        combine(nsdDiscovery.discoveredPeers, storedPeersFlow) { lanPeers, storedPeers ->
            mergePeerLists(lanPeers.map { it.peer }, storedPeers)
        }

    override fun observeIncomingPackages(): Flow<IncomingPackageBridgeModel> =
        incomingPackagesFlow.asSharedFlow()

    override fun observeIncomingPackageEvents(): Flow<IncomingPackageEvent> =
        incomingEventsFlow.asSharedFlow()

    override suspend fun listPeers(): BridgeResult<List<PeerBridgeModel>> {
        val merged = mergePeerLists(nsdDiscovery.discoveredPeers.value.map { it.peer }, storedPeersFlow.value)
        return BridgeResult.Success(merged)
    }

    override suspend fun setPeerTrust(peerIdentifier: String, isTrusted: Boolean): BridgeResult<Unit> {
        val basePeer = storedPeersFlow.value[peerIdentifier]
            ?: nsdDiscovery.findPeerEndpoint(peerIdentifier)?.peer
            ?: return BridgeResult.Failure("Peer not found: $peerIdentifier")
        storedPeersFlow.update { it + (peerIdentifier to basePeer.copy(isTrusted = isTrusted, isSaved = true)) }
        return BridgeResult.Success(Unit)
    }

    override suspend fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String
    ): BridgeResult<Unit> {
        val peer = PeerBridgeModel(
            identifier = identifier,
            displayAlias = alias,
            fingerprintHex = fingerprintHex,
            isTrusted = isTrusted,
            isNearby = false,
            isSaved = true,
            avatarEmoji = avatarEmoji,
            deviceName = resolvedPeerDeviceName(deviceName)
        )
        storedPeersFlow.update { it + (identifier to peer) }
        return BridgeResult.Success(Unit)
    }

    override suspend fun removePeer(identifier: String): BridgeResult<Boolean> {
        val existed = storedPeersFlow.value.containsKey(identifier)
        storedPeersFlow.update { it - identifier }
        return BridgeResult.Success(existed)
    }

    override suspend fun updateLocalDeviceAlias(newAlias: String): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        val trimmed = newAlias.trim()
        if (trimmed.isEmpty()) return@withContext BridgeResult.Failure("Device alias cannot be empty")
        localDisplayAlias = trimmed
        saveLocalAliasPreference(appContext, trimmed)
        restartDiscoveryWithUpdatedIdentity()
        BridgeResult.Success(Unit)
    }

    override suspend fun updateLocalDeviceName(updatedDeviceName: String): BridgeResult<Unit> =
        withContext(Dispatchers.IO) {
            localDeviceName = resolvedPeerDeviceName(updatedDeviceName)
            BridgeResult.Success(Unit)
        }

    override suspend fun resetLocalIdentity(): BridgeResult<String> = withContext(Dispatchers.IO) {
        val regenerated = regenerateLocalIdentityPreference(appContext)
        localUserNameId = regenerated.first
        localDisplayAlias = regenerated.second
        localFingerprint = regenerated.third
        restartDiscoveryWithUpdatedIdentity()
        BridgeResult.Success(localFingerprint)
    }

    private fun restartDiscoveryWithUpdatedIdentity() {
        val boundPort = serverSocket?.localPort
        nsdDiscovery.stop()
        nsdDiscovery = createNsdDiscovery()
        if (boundPort != null) {
            nsdDiscovery.start(boundPort)
        }
    }

    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        if (items.isEmpty()) return@withContext BridgeResult.Failure("Package is empty")
        val targetEndpoint = nsdDiscovery.findPeerEndpoint(targetPeerId)
            ?: return@withContext BridgeResult.Failure("Peer '$targetPeerId' is not reachable on Wi-Fi")

        runCatching {
            executeOutgoingTcpTransfer(targetEndpoint, items)
            BridgeResult.Success(Unit)
        }.getOrElse { error ->
            BridgeResult.Failure(friendlyTransferErrorMessage(error, "Transfer failed"))
        }
    }

    override suspend fun cancelOutgoingTransfer(): BridgeResult<Unit> = withContext(Dispatchers.IO) {
        val outgoing = activeOutgoing ?: return@withContext BridgeResult.Success(Unit)
        activeOutgoing = null
        runCatching {
            encodeReasonFrame(
                WireFrameType.TransferError,
                TransferCancellationConstants.WireCancelledBySenderMessage
            ).writeTo(outgoing.output)
        }
        runCatching { outgoing.socket.close() }
        BridgeResult.Success(Unit)
    }

    override suspend fun acceptIncomingPackage(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<List<IncomingItemBridgeModel>> {
        val offer = activeOffer
        if (offer == null || offer.manifest.packageId != packageId) {
            return BridgeResult.Failure("Incoming transfer session expired")
        }
        val resultDeferred = CompletableDeferred<BridgeResult<List<IncomingItemBridgeModel>>>()
        offer.decisionDeferred.complete(IncomingDecision.Accept(itemIds, resultDeferred))
        return resultDeferred.await()
    }

    override suspend fun declineIncomingPackage(packageId: String): BridgeResult<Unit> {
        val offer = activeOffer
        if (offer != null && offer.manifest.packageId == packageId) {
            offer.decisionDeferred.complete(IncomingDecision.Decline)
            activeOffer = null
        }
        return BridgeResult.Success(Unit)
    }

    private fun mergePeerLists(
        discovered: List<PeerBridgeModel>,
        stored: Map<String, PeerBridgeModel>
    ): List<PeerBridgeModel> {
        val merged = linkedMapOf<String, PeerBridgeModel>()
        discovered.forEach { peer ->
            val storedPeer = stored[peer.identifier]
            val trusted = storedPeer?.isTrusted ?: peer.isTrusted
            merged[peer.identifier] = peer.copy(
                isTrusted = trusted,
                isNearby = true,
                isSaved = storedPeer != null
            )
        }
        stored.forEach { (id, storedPeer) ->
            if (!merged.containsKey(id)) {
                merged[id] = storedPeer.copy(isNearby = false, isSaved = true)
            }
        }
        return merged.values.sortedBy { it.displayAlias.lowercase() }
    }

    private fun launchAcceptLoop(listener: ServerSocket) {
        scope.launch {
            while (!listener.isClosed) {
                val clientSocket = runCatching { listener.accept() }.getOrNull() ?: break
                launch { handleIncomingClient(clientSocket) }
            }
        }
    }

    private suspend fun handleIncomingClient(socket: Socket) {
        socket.use { activeSocket ->
            activeSocket.soTimeout = NativeWireProtocolConstants.SocketTimeoutMillis
            val input = DataInputStream(BufferedInputStream(activeSocket.getInputStream()))
            val output = DataOutputStream(BufferedOutputStream(activeSocket.getOutputStream()))
            runCatching { processIncomingSession(activeSocket, input, output) }
        }
    }

    private suspend fun processIncomingSession(
        activeSocket: Socket,
        input: DataInputStream,
        output: DataOutputStream
    ) {
        val offerFrame = WireFrame.readFrom(input)
        if (offerFrame.frameType != WireFrameType.ManifestOffer) return
        val manifest = decodeManifestOfferFrame(offerFrame)
        WireFrame(WireFrameType.ManifestPending).writeTo(output)

        val decisionDeferred = CompletableDeferred<IncomingDecision>()
        activeOffer = ActiveIncomingOffer(manifest, decisionDeferred)
        val offerModel = IncomingPackageBridgeModel(
            packageId = manifest.packageId,
            senderAlias = manifest.senderAlias,
            items = manifest.items.map { item ->
                IncomingItemBridgeModel(item.id, item.name, item.byteSize, item.mimeType, item.isTextSnippet)
            }
        )
        incomingPackagesFlow.emit(offerModel)
        incomingEventsFlow.emit(IncomingPackageEvent.OfferReceived(offerModel))

        val decision = awaitIncomingDecision(activeSocket, input, decisionDeferred)
        handleIncomingDecision(manifest, decision, input, output)
        activeOffer = null
    }

    private suspend fun awaitIncomingDecision(
        activeSocket: Socket,
        input: DataInputStream,
        decisionDeferred: CompletableDeferred<IncomingDecision>
    ): IncomingDecision {
        activeSocket.soTimeout = PENDING_OFFER_POLL_TIMEOUT_MILLIS
        try {
            while (!decisionDeferred.isCompleted) {
                pollForSenderCancellation(input, decisionDeferred)
            }
            return decisionDeferred.await()
        } finally {
            activeSocket.soTimeout = NativeWireProtocolConstants.SocketTimeoutMillis
        }
    }

    private fun pollForSenderCancellation(
        input: DataInputStream,
        decisionDeferred: CompletableDeferred<IncomingDecision>
    ) {
        try {
            val frame = WireFrame.readFrom(input)
            if (frame.frameType == WireFrameType.TransferError) {
                val reason = decodeReasonMessage(frame)
                    .ifBlank { TransferCancellationConstants.WireCancelledBySenderMessage }
                decisionDeferred.complete(IncomingDecision.CancelledBySender(reason))
            }
        } catch (_: SocketTimeoutException) {
            Unit
        } catch (_: Exception) {
            if (!decisionDeferred.isCompleted) {
                decisionDeferred.complete(
                    IncomingDecision.CancelledBySender(TransferCancellationConstants.WireCancelledBySenderMessage)
                )
            }
        }
    }

    private suspend fun handleIncomingDecision(
        manifest: WirePackageManifest,
        decision: IncomingDecision,
        input: DataInputStream,
        output: DataOutputStream
    ) {
        when (decision) {
            is IncomingDecision.Decline -> {
                encodeReasonFrame(WireFrameType.TransferRejected, "Declined by user").writeTo(output)
            }
            is IncomingDecision.CancelledBySender -> {
                incomingEventsFlow.emit(
                    IncomingPackageEvent.CancelledBySender(manifest.packageId, decision.reason)
                )
            }
            is IncomingDecision.Accept -> {
                val result = receiveAcceptedItems(manifest, decision.itemIds, input, output)
                decision.resultDeferred.complete(result)
            }
        }
    }

    private fun receiveAcceptedItems(
        manifest: WirePackageManifest,
        requestedIds: List<String>,
        input: DataInputStream,
        output: DataOutputStream
    ): BridgeResult<List<IncomingItemBridgeModel>> = runCatching {
        encodeRequestItemsFrame(requestedIds).writeTo(output)
        val itemsById = manifest.items.associateBy { it.id }
        val savedItems = requestedIds.mapNotNull { itemId ->
            val wireItem = itemsById[itemId] ?: return@mapNotNull null
            receiveAndPersistSingleItem(wireItem, input)
        }
        WireFrame(WireFrameType.TransferComplete).writeTo(output)
        BridgeResult.Success(savedItems)
    }.getOrElse { error ->
        BridgeResult.Failure(friendlyTransferErrorMessage(error, "Failed receiving items"))
    }

    private fun receiveAndPersistSingleItem(
        wireItem: WireManifestItem,
        input: DataInputStream
    ): IncomingItemBridgeModel {
        val headerFrame = WireFrame.readFrom(input)
        if (headerFrame.frameType == WireFrameType.TransferError) {
            val reason = decodeReasonMessage(headerFrame)
                .ifBlank { TransferCancellationConstants.WireCancelledBySenderMessage }
            throw IllegalStateException(reason)
        }
        if (headerFrame.frameType != WireFrameType.ItemHeader) {
            throw IllegalStateException("Expected ItemHeader frame")
        }
        val payloadBytes = readItemChunksUntilComplete(input)
        if (wireItem.isTextSnippet) {
            return IncomingItemBridgeModel(
                identifier = wireItem.id,
                name = wireItem.name,
                byteSize = payloadBytes.size.toLong(),
                mimeType = wireItem.mimeType,
                isTextSnippet = true,
                textContent = String(payloadBytes, Charsets.UTF_8)
            )
        }
        val savedDisplayPath = persistFileToPublicAirShipFolder(
            context = appContext,
            rawFileName = wireItem.name,
            mimeType = wireItem.mimeType,
            payloadBytes = payloadBytes
        )
        return IncomingItemBridgeModel(
            identifier = wireItem.id,
            name = wireItem.name,
            byteSize = payloadBytes.size.toLong(),
            mimeType = wireItem.mimeType,
            savedFilePath = savedDisplayPath
        )
    }

    private fun readItemChunksUntilComplete(input: DataInputStream): ByteArray {
        val buffer = ByteArrayOutputStream()
        while (true) {
            val frame = WireFrame.readFrom(input)
            when (frame.frameType) {
                WireFrameType.ItemChunk -> buffer.write(frame.payloadBytes)
                WireFrameType.ItemComplete -> return buffer.toByteArray()
                else -> throw IllegalStateException("Unexpected frame while receiving item: ${frame.frameType}")
            }
        }
    }

    private fun executeOutgoingTcpTransfer(
        endpoint: DiscoveredLanPeer,
        items: List<OutgoingAttachmentBridgeModel>
    ) {
        val preparedPayloads = items.associate { item -> item.identifier to readAttachmentBytes(item) }
        val wireItems = items.map { item ->
            val rawBytes = preparedPayloads[item.identifier] ?: ByteArray(0)
            WireManifestItem(
                id = item.identifier,
                name = item.name,
                byteSize = rawBytes.size.toLong(),
                mimeType = item.mimeType,
                isTextSnippet = item.textContent != null,
                sha256Hex = computeSha256Hex(rawBytes)
            )
        }
        val manifest = WirePackageManifest(
            packageId = UUID.randomUUID().toString(),
            senderId = localUserNameId,
            senderAlias = localDisplayAlias,
            senderFingerprint = localFingerprint,
            items = wireItems
        )

        Socket().use { socket ->
            socket.connect(InetSocketAddress(endpoint.hostAddress, endpoint.port), NativeWireProtocolConstants.SocketTimeoutMillis)
            socket.soTimeout = NativeWireProtocolConstants.SocketTimeoutMillis
            val input = DataInputStream(BufferedInputStream(socket.getInputStream()))
            val output = DataOutputStream(BufferedOutputStream(socket.getOutputStream()))
            activeOutgoing = ActiveOutgoingTransfer(socket, output)
            try {
                encodeManifestOfferFrame(manifest).writeTo(output)
                driveOutgoingExchange(wireItems.associateBy { it.id }, preparedPayloads, input, output)
            } finally {
                if (activeOutgoing?.socket === socket) {
                    activeOutgoing = null
                }
            }
        }
    }

    private fun driveOutgoingExchange(
        wireItemsById: Map<String, WireManifestItem>,
        payloadsById: Map<String, ByteArray>,
        input: DataInputStream,
        output: DataOutputStream
    ) {
        while (true) {
            val responseFrame = WireFrame.readFrom(input)
            when (responseFrame.frameType) {
                WireFrameType.ManifestPending -> Unit
                WireFrameType.RequestItems -> {
                    val requestedIds = decodeRequestedItemIds(responseFrame)
                    requestedIds.forEach { itemId ->
                        val wireItem = wireItemsById[itemId] ?: return@forEach
                        val rawBytes = payloadsById[itemId] ?: ByteArray(0)
                        streamSingleItemBytes(wireItem, rawBytes, output)
                    }
                }
                WireFrameType.TransferComplete -> return
                WireFrameType.TransferRejected -> throw IllegalStateException("Transfer rejected by recipient")
                WireFrameType.TransferError -> throw IllegalStateException("Transfer error reported by recipient")
                else -> throw IllegalStateException("Unexpected response frame: ${responseFrame.frameType}")
            }
        }
    }

    private fun streamSingleItemBytes(
        wireItem: WireManifestItem,
        rawBytes: ByteArray,
        output: DataOutputStream
    ) {
        encodeItemHeaderFrame(wireItem).writeTo(output)
        var offset = 0
        while (offset < rawBytes.size) {
            val end = minOf(offset + NativeWireProtocolConstants.ChunkByteSize, rawBytes.size)
            WireFrame(WireFrameType.ItemChunk, rawBytes.copyOfRange(offset, end)).writeTo(output)
            offset = end
        }
        encodeItemCompleteFrame(wireItem.id).writeTo(output)
    }

    private fun readAttachmentBytes(item: OutgoingAttachmentBridgeModel): ByteArray {
        val text = item.textContent
        if (text != null) return text.toByteArray(Charsets.UTF_8)
        val uriString = item.contentUri ?: return ByteArray(0)
        return appContext.contentResolver.openInputStream(Uri.parse(uriString))?.use { it.readBytes() }
            ?: ByteArray(0)
    }
}
