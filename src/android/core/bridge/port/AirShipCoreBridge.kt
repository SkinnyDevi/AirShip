package com.airship.corebridge

import com.airship.designsystem.UiText
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

// -----------------------------------------------------------------------------
// 1. Core Bridge Interface (DIP)
// -----------------------------------------------------------------------------

interface AirShipCoreBridge {
    fun getLocalUserNameId(): String
    fun getLocalDisplayAlias(): String
    fun getLocalAvatarEmoji(): String = TransferProtocolConstants.DefaultAvatarEmoji
    fun getLocalDeviceName(): String = ""
    fun getLocalFingerprint(): String
    fun getLocalPublicKeyBytes(): ByteArray = ByteArray(0)
    fun currentLocalIdentity(): LocalDeviceIdentity = LocalDeviceIdentity(
        userNameId = getLocalUserNameId(),
        displayAlias = getLocalDisplayAlias(),
        avatarEmoji = getLocalAvatarEmoji(),
        deviceName = getLocalDeviceName(),
        fingerprintHex = getLocalFingerprint(),
        publicKeyBytes = getLocalPublicKeyBytes()
    )
    fun observeLocalIdentity(): StateFlow<LocalDeviceIdentity> = MutableStateFlow(currentLocalIdentity())
    fun networkStateFlow(): StateFlow<NetworkInterfaceState> = MutableStateFlow(getNetworkState())
    fun setAuthenticatedSession(isAuthenticated: Boolean) {}
    fun getNetworkStatusText(): UiText = getNetworkState().statusText
    fun getNetworkState(): NetworkInterfaceState
    fun observeNetworkState(): Flow<NetworkInterfaceState>
    fun observeNetworkStatus(): Flow<NetworkInterfaceState> = observeNetworkState()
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
    suspend fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String = TransferProtocolConstants.DefaultAvatarEmoji,
        deviceName: String = ""
    ): BridgeResult<Unit>

    suspend fun removePeer(identifier: String): BridgeResult<Boolean>
    suspend fun updateLocalAlias(updatedAlias: String): BridgeResult<Unit> =
        updateLocalDeviceAlias(updatedAlias)

    suspend fun updateLocalDeviceAlias(newAlias: String): BridgeResult<Unit>
    suspend fun updateLocalDeviceName(updatedDeviceName: String): BridgeResult<Unit> =
        BridgeResult.Success(Unit)

    suspend fun updateLocalAvatarEmoji(updatedEmoji: String): BridgeResult<Unit> =
        BridgeResult.Success(Unit)

    suspend fun resetLocalIdentity(): BridgeResult<String>
    suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit = {}
    ): BridgeResult<Unit>

    suspend fun cancelOutgoingTransfer(): BridgeResult<Unit>
    suspend fun acceptIncomingPackage(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit = {}
    ): BridgeResult<List<IncomingItemBridgeModel>>

    suspend fun downloadIncomingItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit = {}
    ): BridgeResult<List<IncomingItemBridgeModel>> =
        acceptIncomingPackage(packageId, itemIds, onProgress)

    suspend fun finishIncomingPackage(packageId: String): BridgeResult<Unit> =
        BridgeResult.Success(Unit)

    suspend fun rejectIncomingPackage(packageId: String, reason: String): BridgeResult<Unit> =
        declineIncomingPackage(packageId)

    suspend fun declineIncomingPackage(packageId: String): BridgeResult<Unit>
}

