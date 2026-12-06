package com.airship.corebridge

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

// -----------------------------------------------------------------------------
// 1. Primitive Bridge Models
// -----------------------------------------------------------------------------

data class PeerBridgeModel(
    val identifier: String,
    val displayAlias: String,
    val fingerprintHex: String,
    val isTrusted: Boolean,
    val isNearby: Boolean = false,
    val isSaved: Boolean = false
)

data class ManifestItemBridgeModel(
    val identifier: String,
    val itemName: String,
    val byteSize: Long,
    val mimeType: String
)

data class ManifestBridgeModel(
    val identifier: String,
    val senderIdentifier: String,
    val items: List<ManifestItemBridgeModel>
) {
    val totalByteSize: Long
        get() = items.sumOf { it.byteSize }
}

data class OutgoingAttachmentBridgeModel(
    val identifier: String,
    val name: String,
    val byteSize: Long,
    val mimeType: String,
    val contentUri: String? = null,
    val textContent: String? = null
)

data class IncomingItemBridgeModel(
    val identifier: String,
    val name: String,
    val byteSize: Long,
    val mimeType: String,
    val isTextSnippet: Boolean = false,
    val textContent: String? = null,
    val savedFilePath: String? = null
)

data class IncomingPackageBridgeModel(
    val packageId: String,
    val senderAlias: String,
    val items: List<IncomingItemBridgeModel>
)

sealed class IncomingPackageEvent {
    data class OfferReceived(val offer: IncomingPackageBridgeModel) : IncomingPackageEvent()
    data class CancelledBySender(val packageId: String, val reason: String) : IncomingPackageEvent()
}

sealed class BridgeResult<out T> {
    data class Success<T>(val value: T) : BridgeResult<T>()
    data class Failure(val message: String) : BridgeResult<Nothing>()
}

// -----------------------------------------------------------------------------
// 2. Core Bridge Interface (DIP)
// -----------------------------------------------------------------------------

interface AirShipCoreBridge {
    fun getLocalUserNameId(): String
    fun getLocalDisplayAlias(): String
    fun getLocalFingerprint(): String
    fun getNetworkState(): NetworkInterfaceState
    fun observeNetworkState(): Flow<NetworkInterfaceState>
    suspend fun startBroadcasting(): BridgeResult<Unit>
    suspend fun stopBroadcasting(): BridgeResult<Unit>
    suspend fun refreshDiscovery(): BridgeResult<Unit>
    suspend fun recoverNetworkInterface(): BridgeResult<Unit>
    suspend fun handleAppForegrounded(): BridgeResult<Unit>
    fun observePeers(): Flow<List<PeerBridgeModel>>
    fun observeIncomingPackages(): Flow<IncomingPackageBridgeModel>
    fun observeIncomingPackageEvents(): Flow<IncomingPackageEvent>
    suspend fun listPeers(): BridgeResult<List<PeerBridgeModel>>
    suspend fun setPeerTrust(peerIdentifier: String, isTrusted: Boolean): BridgeResult<Unit>
    suspend fun addPeer(identifier: String, alias: String, fingerprintHex: String, isTrusted: Boolean): BridgeResult<Unit>
    suspend fun removePeer(identifier: String): BridgeResult<Boolean>
    suspend fun updateLocalDeviceAlias(newAlias: String): BridgeResult<Unit>
    suspend fun resetLocalIdentity(): BridgeResult<String>
    suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>
    ): BridgeResult<Unit>
    suspend fun cancelOutgoingTransfer(): BridgeResult<Unit>
    suspend fun acceptIncomingPackage(
        packageId: String,
        itemIds: List<String>
    ): BridgeResult<List<IncomingItemBridgeModel>>
    suspend fun declineIncomingPackage(packageId: String): BridgeResult<Unit>
}

// -----------------------------------------------------------------------------
// 3. Mock Protocol Stub for Testing & UDF Previews (LSP)
// -----------------------------------------------------------------------------

class MockCoreBridge(
    private var localUserNameId: String = "USER_KOTLIN_DEVICE",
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
    private val incomingPackagesFlow = MutableSharedFlow<IncomingPackageBridgeModel>(extraBufferCapacity = 4)
    private val incomingEventsFlow = MutableSharedFlow<IncomingPackageEvent>(extraBufferCapacity = 8)
    var cancelOutgoingTransferCallCount: Int = 0
        private set
    var recoverNetworkCallCount: Int = 0
        private set

    fun setNetworkState(state: NetworkInterfaceState) {
        networkStateFlow.value = state
    }

    fun emitIncomingEvent(event: IncomingPackageEvent) {
        if (event is IncomingPackageEvent.OfferReceived) {
            incomingPackagesFlow.tryEmit(event.offer)
        }
        incomingEventsFlow.tryEmit(event)
    }

    override fun getLocalUserNameId(): String = localUserNameId

    override fun getLocalDisplayAlias(): String = localUserNameId

    override fun getLocalFingerprint(): String = localFingerprint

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
        isTrusted: Boolean
    ): BridgeResult<Unit> {
        val newPeer = PeerBridgeModel(identifier, alias, fingerprintHex, isTrusted, isNearby = false, isSaved = true)
        peerStateFlow.value = peerStateFlow.value + newPeer
        return BridgeResult.Success(Unit)
    }

    override suspend fun removePeer(identifier: String): BridgeResult<Boolean> {
        val initialSize = peerStateFlow.value.size
        peerStateFlow.value = peerStateFlow.value.filterNot { it.identifier == identifier }
        return BridgeResult.Success(peerStateFlow.value.size < initialSize)
    }

    override suspend fun updateLocalDeviceAlias(newAlias: String): BridgeResult<Unit> {
        localUserNameId = newAlias.trim().ifEmpty { localUserNameId }
        return BridgeResult.Success(Unit)
    }

    override suspend fun resetLocalIdentity(): BridgeResult<String> {
        localFingerprint = localFingerprint.reversed()
        return BridgeResult.Success(localFingerprint)
    }

    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>
    ): BridgeResult<Unit> = BridgeResult.Success(Unit)

    override suspend fun cancelOutgoingTransfer(): BridgeResult<Unit> {
        cancelOutgoingTransferCallCount += 1
        return BridgeResult.Success(Unit)
    }

    override suspend fun acceptIncomingPackage(
        packageId: String,
        itemIds: List<String>
    ): BridgeResult<List<IncomingItemBridgeModel>> = BridgeResult.Success(emptyList())

    override suspend fun declineIncomingPackage(packageId: String): BridgeResult<Unit> =
        BridgeResult.Success(Unit)
}
