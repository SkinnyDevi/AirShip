package com.airship.corebridge.rustcore

import android.content.Context
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.toDomainResult
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.core.NetworkTransportPort
import com.airship.domain.port.core.PackageReceiverPort
import com.airship.domain.port.core.PackageSenderPort
import com.airship.domain.port.core.PeerDirectoryPort
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow

class RustAirShipCoreFacade(
    val bridge: AirShipCoreBridge
) : LocalIdentityPort,
    NetworkTransportPort,
    PeerDirectoryPort,
    PackageSenderPort,
    PackageReceiverPort {

    constructor(appContext: Context) : this(RustAirShipCoreBridge(appContext))

    override val identityStream: StateFlow<LocalDeviceIdentity>
        get() = bridge.observeLocalIdentity()

    override fun currentIdentity(): LocalDeviceIdentity = bridge.currentLocalIdentity()

    override suspend fun updateAlias(updatedAlias: String): DomainResult<Unit> =
        bridge.updateLocalDeviceAlias(updatedAlias).toDomainResult()

    override suspend fun updateAvatarEmoji(updatedEmoji: String): DomainResult<Unit> =
        bridge.updateLocalAvatarEmoji(updatedEmoji).toDomainResult()

    override suspend fun updateDeviceName(updatedDeviceName: String): DomainResult<Unit> =
        bridge.updateLocalDeviceName(updatedDeviceName).toDomainResult()

    override suspend fun resetIdentity(): DomainResult<String> =
        bridge.resetLocalIdentity().toDomainResult()

    override val networkStateStream: StateFlow<NetworkInterfaceState>
        get() = bridge.networkStateFlow()

    override fun currentNetworkState(): NetworkInterfaceState = bridge.getNetworkState()

    override suspend fun start(): DomainResult<Unit> =
        bridge.startBroadcasting().toDomainResult()

    override suspend fun stop(): DomainResult<Unit> =
        bridge.stopBroadcasting().toDomainResult()

    override suspend fun restart(): DomainResult<Unit> =
        bridge.recoverNetworkInterface().toDomainResult()

    override suspend fun refreshDiscovery(): DomainResult<Unit> =
        bridge.refreshDiscovery().toDomainResult()

    override suspend fun handleAppForegrounded(): DomainResult<Unit> =
        bridge.handleAppForegrounded().toDomainResult()

    override val peersStream: Flow<List<PeerBridgeModel>>
        get() = bridge.observePeers()

    override fun setAuthenticatedSession(isAuthenticated: Boolean) {
        bridge.setAuthenticatedSession(isAuthenticated)
    }

    override suspend fun listPeers(): DomainResult<List<PeerBridgeModel>> =
        bridge.listPeers().toDomainResult()

    override suspend fun addPeer(peer: PeerBridgeModel): DomainResult<Unit> =
        bridge.addPeer(
            identifier = peer.identifier,
            alias = peer.displayAlias,
            fingerprintHex = peer.fingerprintHex,
            isTrusted = peer.isTrusted,
            avatarEmoji = peer.avatarEmoji,
            deviceName = peer.deviceName
        ).toDomainResult()

    override suspend fun removePeer(id: String): DomainResult<Boolean> =
        bridge.removePeer(id).toDomainResult()

    override suspend fun setPeerTrust(id: String, isTrusted: Boolean): DomainResult<Unit> =
        bridge.setPeerTrust(id, isTrusted).toDomainResult()

    override suspend fun revokeCloudTrustSession(): DomainResult<Unit> {
        bridge.setAuthenticatedSession(false)
        val peers = when (val result = listPeers()) {
            is DomainResult.Success -> result.value
            is DomainResult.Failure -> return result
        }
        peers.filter { it.isTrusted }.forEach { peer ->
            val revokeResult = setPeerTrust(peer.identifier, isTrusted = false)
            if (revokeResult is DomainResult.Failure) return revokeResult
        }
        return DomainResult.Success(Unit)
    }

    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): DomainResult<Unit> =
        bridge.sendPackage(targetPeerId, items, onProgress).toDomainResult()

    override suspend fun cancelOutgoingTransfer(): DomainResult<Unit> =
        bridge.cancelOutgoingTransfer().toDomainResult()

    override val incomingPackageEvents: Flow<IncomingPackageEvent>
        get() = bridge.observeIncomingPackageEvents()

    override suspend fun downloadItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): DomainResult<List<IncomingItemBridgeModel>> =
        bridge.acceptIncomingPackage(packageId, itemIds, onProgress).toDomainResult()

    override suspend fun finishPackage(packageId: String): DomainResult<Unit> =
        bridge.finishIncomingPackage(packageId).toDomainResult()

    override suspend fun rejectPackage(packageId: String, reason: String): DomainResult<Unit> =
        bridge.rejectIncomingPackage(packageId, reason).toDomainResult()
}
