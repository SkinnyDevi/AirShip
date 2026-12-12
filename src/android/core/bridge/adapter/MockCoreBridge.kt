package com.airship.corebridge

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

// -----------------------------------------------------------------------------
// Mock Protocol Stub for Testing & UDF Previews (LSP)
// -----------------------------------------------------------------------------

class MockCoreBridge(
    private var localUserNameId: String = "USER_KOTLIN_DEVICE",
    private var localDisplayAlias: String = localUserNameId,
    private var localAvatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
    private var localDeviceName: String = "Kotlin Mock Device",
    private var localFingerprint: String = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef",
    initialPeers: List<PeerBridgeModel> = emptyList(),
    initialNetworkState: NetworkInterfaceState = NetworkInterfaceState.Active
) : AirShipCoreBridge {

    private val peerStateFlow = MutableStateFlow(
        initialPeers.map { peer ->
            if (!peer.isNearby && !peer.isSaved) peer.copy(isSaved = true) else peer
        }
    )
    private val networkStateFlow = MutableStateFlow(initialNetworkState)
    private val identityStateFlow = MutableStateFlow(
        LocalDeviceIdentity(
            userNameId = localUserNameId,
            displayAlias = localDisplayAlias,
            avatarEmoji = localAvatarEmoji,
            deviceName = localDeviceName,
            fingerprintHex = localFingerprint,
            publicKeyBytes = localFingerprint.toByteArray(Charsets.UTF_8)
        )
    )
    private val incomingPackagesFlow = MutableSharedFlow<IncomingPackageBridgeModel>(extraBufferCapacity = 4)
    private val incomingEventsFlow = MutableSharedFlow<IncomingPackageEvent>(extraBufferCapacity = 8)
    private val incomingOffersById = mutableMapOf<String, IncomingPackageBridgeModel>()

    var cancelOutgoingTransferCallCount: Int = 0
        private set
    var recoverNetworkCallCount: Int = 0
        private set
    var finishIncomingPackageCallCount: Int = 0
        private set
    var rejectIncomingPackageCallCount: Int = 0
        private set
    var lastSendProgressPhases: List<TransferProgressPhase> = emptyList()
        private set
    var isAuthenticatedSession: Boolean = false
        private set

    fun setNetworkState(state: NetworkInterfaceState) {
        networkStateFlow.value = state
    }

    fun emitIncomingEvent(event: IncomingPackageEvent) {
        if (event is IncomingPackageEvent.OfferReceived) {
            incomingOffersById[event.offer.packageId] = event.offer
            incomingPackagesFlow.tryEmit(event.offer)
        }
        incomingEventsFlow.tryEmit(event)
    }

    override fun getLocalUserNameId(): String = localUserNameId

    override fun getLocalDisplayAlias(): String = localDisplayAlias

    override fun getLocalAvatarEmoji(): String = localAvatarEmoji

    override fun getLocalDeviceName(): String = localDeviceName

    override fun getLocalFingerprint(): String = localFingerprint

    override fun getLocalPublicKeyBytes(): ByteArray = localFingerprint.toByteArray(Charsets.UTF_8)

    override fun currentLocalIdentity(): LocalDeviceIdentity = identityStateFlow.value

    override fun observeLocalIdentity(): StateFlow<LocalDeviceIdentity> = identityStateFlow.asStateFlow()

    override fun networkStateFlow(): StateFlow<NetworkInterfaceState> = networkStateFlow.asStateFlow()

    override fun setAuthenticatedSession(isAuthenticated: Boolean) {
        isAuthenticatedSession = isAuthenticated
    }

    override fun getNetworkState(): NetworkInterfaceState = networkStateFlow.value

    override fun observeNetworkState(): Flow<NetworkInterfaceState> = networkStateFlow.asStateFlow()

    override suspend fun startBroadcasting(): BridgeResult<Unit> {
        networkStateFlow.value = NetworkInterfaceState.Active
        return BridgeResult.Success(Unit)
    }

    override suspend fun stopBroadcasting(): BridgeResult<Unit> {
        networkStateFlow.value = NetworkInterfaceState.Stopped
        return BridgeResult.Success(Unit)
    }

    override suspend fun refreshDiscovery(): BridgeResult<Unit> = BridgeResult.Success(Unit)

    override suspend fun recoverNetworkInterface(): BridgeResult<Unit> {
        recoverNetworkCallCount += 1
        networkStateFlow.value = NetworkInterfaceState.Active
        return BridgeResult.Success(Unit)
    }

    override suspend fun handleAppForegrounded(): BridgeResult<Unit> = BridgeResult.Success(Unit)

    override fun observePeers(): Flow<List<PeerBridgeModel>> = peerStateFlow.asStateFlow()

    override fun observeIncomingPackages(): Flow<IncomingPackageBridgeModel> = incomingPackagesFlow.asSharedFlow()

    override fun observeIncomingPackageEvents(): Flow<IncomingPackageEvent> = incomingEventsFlow.asSharedFlow()

    override suspend fun listPeers(): BridgeResult<List<PeerBridgeModel>> {
        return BridgeResult.Success(peerStateFlow.value)
    }

    override suspend fun setPeerTrust(peerIdentifier: String, isTrusted: Boolean): BridgeResult<Unit> {
        val updatedList = peerStateFlow.value.map { peer ->
            if (peer.identifier == peerIdentifier) peer.copy(isTrusted = isTrusted, isSaved = true) else peer
        }
        peerStateFlow.value = updatedList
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
        val existing = peerStateFlow.value.firstOrNull { it.identifier.equals(identifier, ignoreCase = true) }
        val newPeer = PeerBridgeModel(
            identifier = identifier,
            displayAlias = alias,
            fingerprintHex = fingerprintHex,
            isTrusted = isTrusted,
            isNearby = existing?.isNearby ?: false,
            isSaved = true,
            avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji),
            deviceName = resolvedPeerDeviceName(deviceName)
        )
        peerStateFlow.value = peerStateFlow.value.filterNot {
            it.identifier.equals(identifier, ignoreCase = true)
        } + newPeer
        return BridgeResult.Success(Unit)
    }

    override suspend fun removePeer(identifier: String): BridgeResult<Boolean> {
        val initialSize = peerStateFlow.value.size
        peerStateFlow.value = peerStateFlow.value.filterNot { it.identifier == identifier }
        return BridgeResult.Success(peerStateFlow.value.size < initialSize)
    }

    override suspend fun updateLocalDeviceAlias(newAlias: String): BridgeResult<Unit> {
        val trimmed = newAlias.trim()
        if (trimmed.isEmpty()) return BridgeResult.Failure("Device alias cannot be empty")
        localDisplayAlias = trimmed
        localUserNameId = trimmed
        publishIdentity()
        return BridgeResult.Success(Unit)
    }

    override suspend fun updateLocalAvatarEmoji(updatedEmoji: String): BridgeResult<Unit> {
        localAvatarEmoji = resolvedPeerAvatarEmoji(updatedEmoji)
        publishIdentity()
        return BridgeResult.Success(Unit)
    }

    override suspend fun updateLocalDeviceName(updatedDeviceName: String): BridgeResult<Unit> {
        localDeviceName = resolvedPeerDeviceName(updatedDeviceName)
        publishIdentity()
        return BridgeResult.Success(Unit)
    }

    override suspend fun resetLocalIdentity(): BridgeResult<String> {
        localFingerprint = localFingerprint.reversed()
        publishIdentity()
        return BridgeResult.Success(localFingerprint)
    }

    private fun publishIdentity() {
        identityStateFlow.value = LocalDeviceIdentity(
            userNameId = localUserNameId,
            displayAlias = localDisplayAlias,
            avatarEmoji = localAvatarEmoji,
            deviceName = localDeviceName,
            fingerprintHex = localFingerprint,
            publicKeyBytes = localFingerprint.toByteArray(Charsets.UTF_8)
        )
    }

    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<Unit> {
        val totalBytes = items.sumOf { it.byteSize.coerceAtLeast(0L) }
        val phases = listOf(
            TransferProgressPhase.Connecting,
            TransferProgressPhase.AwaitingApproval,
            TransferProgressPhase.Transferring(totalBytes, totalBytes),
            TransferProgressPhase.Completed
        )
        lastSendProgressPhases = phases
        phases.forEach { onProgress(TransferProgressUpdate(it)) }
        return BridgeResult.Success(Unit)
    }

    override suspend fun cancelOutgoingTransfer(): BridgeResult<Unit> {
        cancelOutgoingTransferCallCount += 1
        return BridgeResult.Success(Unit)
    }

    override suspend fun acceptIncomingPackage(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<List<IncomingItemBridgeModel>> {
        val offer = incomingOffersById[packageId]
        val requestedSet = itemIds.toSet()
        val downloaded = offer?.items
            ?.filter { it.identifier in requestedSet }
            ?.map { item ->
                if (item.isTextSnippet) item
                else item.copy(savedFilePath = "Downloads/${TransferProtocolConstants.ReceivedFolderName}/${item.name}")
            }
            ?: emptyList()
        onProgress(TransferProgressUpdate(TransferProgressPhase.Completed))
        return BridgeResult.Success(downloaded)
    }

    override suspend fun finishIncomingPackage(packageId: String): BridgeResult<Unit> {
        finishIncomingPackageCallCount += 1
        incomingOffersById.remove(packageId)
        return BridgeResult.Success(Unit)
    }

    override suspend fun rejectIncomingPackage(packageId: String, reason: String): BridgeResult<Unit> {
        rejectIncomingPackageCallCount += 1
        incomingOffersById.remove(packageId)
        return BridgeResult.Success(Unit)
    }

    override suspend fun declineIncomingPackage(packageId: String): BridgeResult<Unit> =
        rejectIncomingPackage(packageId, "Declined by user")
}

