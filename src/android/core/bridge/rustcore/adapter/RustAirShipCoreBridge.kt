package com.airship.corebridge.rustcore

import android.content.Context
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.AndroidWifiConnectivityMonitor
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.NetworkInterfaceRecoveryWorker
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.NetworkRecoveryTransport
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.TransferProtocolConstants
import com.airship.corebridge.WifiConnectivityMonitoring
import com.airship.corebridge.platform.ForegroundTransferGuard
import com.airship.corebridge.platform.ForegroundTransferGuarding
import com.airship.corebridge.platform.MediaStoreStorageExporter
import com.airship.corebridge.platform.NsdPeerBrowser
import com.airship.corebridge.platform.NsdPeerBrowsing
import com.airship.corebridge.platform.NsdPortAdvertiser
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import com.airship.corebridge.platform.NsdPortAdvertising
import com.airship.corebridge.platform.ReceivedFileExporting
import com.airship.corebridge.platform.defaultAndroidDeviceName
import com.airship.corebridge.platform.isGenericFallbackDeviceName
import com.airship.corebridge.resolvedPeerDeviceName
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// -----------------------------------------------------------------------------
// 1. Bridge Result & Core Initialization Helpers (DRY)
// -----------------------------------------------------------------------------

private inline fun <T> runBridgeCall(operation: () -> T): BridgeResult<T> = try {
    BridgeResult.Success(operation())
} catch (error: CoreBridgeError) {
    BridgeResult.Failure(error.message, error)
} catch (error: Throwable) {
    val mapped = mapFfiException(error)
    BridgeResult.Failure(mapped.message, mapped)
}

private fun createDefaultRustCore(context: Context, defaultAlias: String): RustCoreControlling =
    try {
        RustCoreControllerAdapter(
            storageDirectory = defaultRustCoreStorageDirectory(context),
            downloadsDirectory = defaultRustStagingDownloadsDirectory(context),
            defaultAlias = defaultAlias,
            contentResolver = context.applicationContext.contentResolver
        )
    } catch (error: Throwable) {
        FallbackUnavailableRustCore(error, defaultAlias)
    }

// -----------------------------------------------------------------------------
// 2. Production Rust-Backed AirShipCoreBridge (Facade Pattern)
// -----------------------------------------------------------------------------

class RustAirShipCoreBridge(
    private val rustCore: RustCoreControlling,
    private val portAdvertiser: NsdPortAdvertising,
    private val peerBrowser: NsdPeerBrowsing,
    fileExporter: ReceivedFileExporting,
    foregroundTransferGuard: ForegroundTransferGuarding,
    private val defaultAlias: String = defaultAndroidDeviceAlias(),
    private val defaultDeviceName: String = defaultAndroidDeviceName(),
    private val bindHost: String = TransferProtocolConstants.DefaultBindHost,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    wifiMonitorFactory: ((onAvailable: () -> Unit, onLinkChanged: () -> Unit, onLost: () -> Unit) -> WifiConnectivityMonitoring)? = null
) : AirShipCoreBridge {

    constructor(appContext: Context) : this(
        rustCore = createDefaultRustCore(appContext, defaultAndroidDeviceAlias()),
        portAdvertiser = NsdPortAdvertiser(appContext),
        peerBrowser = NsdPeerBrowser(appContext),
        fileExporter = MediaStoreStorageExporter(appContext),
        foregroundTransferGuard = ForegroundTransferGuard(appContext),
        defaultAlias = defaultAndroidDeviceAlias(),
        defaultDeviceName = defaultAndroidDeviceName(),
        wifiMonitorFactory = { onAvailable, onLinkChanged, onLost ->
            AndroidWifiConnectivityMonitor(
                context = appContext,
                onWifiAvailable = onAvailable,
                onWifiLinkChanged = onLinkChanged,
                onWifiLost = onLost
            )
        }
    )

    private val scope = CoroutineScope(SupervisorJob() + ioDispatcher)
    private val peerDirectory = PeerDirectorySynchronizer(rustCore, peerBrowser)
    private val transferCoordinator = TransferSessionCoordinator(
        rustCore = rustCore,
        peerBrowser = peerBrowser,
        fileExporter = fileExporter,
        foregroundTransferGuard = foregroundTransferGuard
    )

    private val _identityFlow = MutableStateFlow(loadIdentitySafely())

    private var cachedIdentity: LocalDeviceIdentity
        get() = _identityFlow.value
        set(value) {
            _identityFlow.value = value
        }

    private val recoveryWorker = NetworkInterfaceRecoveryWorker(
        transport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> = startTransportInternal()
            override suspend fun stopTransport() = stopTransportInternal()
        },
        scope = scope
    )

    private val wifiMonitor: WifiConnectivityMonitoring? = wifiMonitorFactory?.invoke(
        { scope.launch { recoveryWorker.handleWifiAvailable() } },
        { scope.launch { recoveryWorker.handleWifiLinkChanged() } },
        { scope.launch { recoveryWorker.handleWifiLost() } }
    )

    override fun getLocalUserNameId(): String = cachedIdentity.userNameId

    override fun getLocalDisplayAlias(): String = cachedIdentity.displayAlias

    override fun getLocalAvatarEmoji(): String = cachedIdentity.avatarEmoji

    override fun getLocalDeviceName(): String = cachedIdentity.deviceName

    override fun getLocalFingerprint(): String = cachedIdentity.fingerprintHex

    override fun getLocalPublicKeyBytes(): ByteArray = cachedIdentity.publicKeyBytes

    override fun currentLocalIdentity(): LocalDeviceIdentity = cachedIdentity

    override fun observeLocalIdentity(): StateFlow<LocalDeviceIdentity> = _identityFlow.asStateFlow()

    override fun networkStateFlow(): StateFlow<NetworkInterfaceState> = recoveryWorker.stateFlow

    override fun setAuthenticatedSession(isAuthenticated: Boolean) {
        runCatching { rustCore.setAuthenticatedSession(isAuthenticated) }
    }

    override fun getNetworkState(): NetworkInterfaceState = recoveryWorker.stateFlow.value

    override fun observeNetworkState(): Flow<NetworkInterfaceState> = recoveryWorker.stateFlow

    override suspend fun startBroadcasting(): BridgeResult<Unit> = withContext(ioDispatcher) {
        wifiMonitor?.startObserving()
        if (wifiMonitor?.hasActiveWifi() == false) {
            recoveryWorker.start()
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Success(Unit)
        }
        recoveryWorker.start()
    }

    override suspend fun stopBroadcasting(): BridgeResult<Unit> = withContext(ioDispatcher) {
        wifiMonitor?.stopObserving()
        recoveryWorker.stop()
        BridgeResult.Success(Unit)
    }

    override suspend fun refreshDiscovery(): BridgeResult<Unit> = withContext(ioDispatcher) {
        if (wifiMonitor?.hasActiveWifi() == false) {
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Failure(
                message = "Wi-Fi is not connected",
                uiText = UiText.Resource(R.string.airship_wi_fi_is_not_connected)
            )
        }
        if (rustCore.boundListeningPort() == null || !recoveryWorker.stateFlow.value.isHealthy) {
            return@withContext recoveryWorker.triggerManualRecovery()
        }
        runBridgeCall { peerBrowser.refreshBrowsing() }
    }

    override suspend fun recoverNetworkInterface(): BridgeResult<Unit> = withContext(ioDispatcher) {
        wifiMonitor?.startObserving()
        if (wifiMonitor?.hasActiveWifi() == false) {
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Failure(
                message = "Wi-Fi is turned off. Connect to a Wi-Fi network first.",
                uiText = UiText.Resource(R.string.airship_wi_fi_is_turned_off_connect_to_a_wi_fi_network_f)
            )
        }
        recoveryWorker.triggerManualRecovery()
    }

    override suspend fun handleAppForegrounded(): BridgeResult<Unit> = withContext(ioDispatcher) {
        wifiMonitor?.startObserving()
        if (wifiMonitor?.hasActiveWifi() == false) {
            recoveryWorker.handleWifiLost()
            return@withContext BridgeResult.Success(Unit)
        }
        if (rustCore.boundListeningPort() == null) {
            return@withContext recoveryWorker.triggerManualRecovery()
        }
        recoveryWorker.handleAppForegrounded()
    }

    override fun observePeers(): Flow<List<PeerBridgeModel>> = peerDirectory.observePeers()

    override fun observeIncomingPackages(): Flow<IncomingPackageBridgeModel> =
        transferCoordinator.observeIncomingPackages()

    override fun observeIncomingPackageEvents(): Flow<IncomingPackageEvent> =
        transferCoordinator.observeIncomingPackageEvents()

    override suspend fun listPeers(): BridgeResult<List<PeerBridgeModel>> = withContext(ioDispatcher) {
        runBridgeCall { peerDirectory.listMergedPeers() }
    }

    override suspend fun setPeerTrust(peerIdentifier: String, isTrusted: Boolean): BridgeResult<Unit> =
        withContext(ioDispatcher) {
            runBridgeCall { peerDirectory.setPeerTrust(peerIdentifier, isTrusted) }
        }

    override suspend fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String
    ): BridgeResult<Unit> = withContext(ioDispatcher) {
        runBridgeCall {
            peerDirectory.addPeer(identifier, alias, fingerprintHex, isTrusted, avatarEmoji, deviceName)
        }
    }

    override suspend fun removePeer(identifier: String): BridgeResult<Boolean> = withContext(ioDispatcher) {
        runBridgeCall { peerDirectory.removePeer(identifier) }
    }

    override suspend fun updateLocalDeviceAlias(newAlias: String): BridgeResult<Unit> = withContext(ioDispatcher) {
        val trimmed = newAlias.trim()
        if (trimmed.isEmpty()) {
            return@withContext BridgeResult.Failure(
                message = "Device alias cannot be empty",
                uiText = UiText.Resource(R.string.airship_device_alias_cannot_be_empty)
            )
        }
        mutateLocalIdentity { rustCore.updateLocalAlias(trimmed) }
    }

    override suspend fun updateLocalAvatarEmoji(updatedEmoji: String): BridgeResult<Unit> =
        withContext(ioDispatcher) {
            mutateLocalIdentity { rustCore.updateLocalAvatarEmoji(updatedEmoji) }
        }

    override suspend fun updateLocalDeviceName(updatedDeviceName: String): BridgeResult<Unit> =
        withContext(ioDispatcher) {
            mutateLocalIdentity { rustCore.updateLocalDeviceName(resolvedPeerDeviceName(updatedDeviceName)) }
        }

    override suspend fun resetLocalIdentity(): BridgeResult<String> = withContext(ioDispatcher) {
        runBridgeCall {
            cachedIdentity = rustCore.resetLocalIdentity(defaultAlias)
            reregisterAdvertiserIfListening()
            cachedIdentity.fingerprintHex
        }
    }

    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<Unit> = withContext(ioDispatcher) {
        runBridgeCall { transferCoordinator.sendPackage(targetPeerId, items, onProgress) }
    }

    override suspend fun cancelOutgoingTransfer(): BridgeResult<Unit> = withContext(ioDispatcher) {
        transferCoordinator.cancelOutgoingTransfer()
        BridgeResult.Success(Unit)
    }

    override suspend fun acceptIncomingPackage(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): BridgeResult<List<IncomingItemBridgeModel>> = withContext(ioDispatcher) {
        runBridgeCall { transferCoordinator.downloadIncomingItems(packageId, itemIds, onProgress) }
    }

    override suspend fun finishIncomingPackage(packageId: String): BridgeResult<Unit> =
        withContext(ioDispatcher) {
            runBridgeCall { transferCoordinator.finishIncomingPackage(packageId) }
        }

    override suspend fun rejectIncomingPackage(packageId: String, reason: String): BridgeResult<Unit> =
        withContext(ioDispatcher) {
            runBridgeCall { transferCoordinator.rejectIncomingPackage(packageId, reason) }
        }

    override suspend fun declineIncomingPackage(packageId: String): BridgeResult<Unit> =
        rejectIncomingPackage(packageId, "Declined by user")

    private fun mutateLocalIdentity(update: () -> LocalDeviceIdentity): BridgeResult<Unit> =
        runBridgeCall {
            cachedIdentity = update()
            reregisterAdvertiserIfListening()
        }

    private fun startTransportInternal(): BridgeResult<Unit> = runBridgeCall {
        val assignedPort = rustCore.startListening(
            bindHost = bindHost,
            port = 0,
            onEvent = transferCoordinator::handleIncomingEvent
        )
        portAdvertiser.startAdvertising(
            identity = cachedIdentity,
            listeningPort = assignedPort,
            onRegistrationFailed = recoveryWorker::handleTransportFailure
        )
        peerBrowser.startBrowsing(
            localPeerId = cachedIdentity.userNameId,
            localServiceNameProvider = portAdvertiser::currentRegisteredServiceName,
            onDiscoveryFailed = recoveryWorker::handleTransportFailure
        )
    }

    private fun stopTransportInternal() {
        peerBrowser.stopBrowsing()
        portAdvertiser.stopAdvertising()
        runCatching { rustCore.stopListening() }
    }

    private fun reregisterAdvertiserIfListening() {
        val boundPort = runCatching { rustCore.boundListeningPort() }.getOrNull() ?: return
        portAdvertiser.startAdvertising(
            identity = cachedIdentity,
            listeningPort = boundPort,
            onRegistrationFailed = recoveryWorker::handleTransportFailure
        )
    }

    private fun loadIdentitySafely(): LocalDeviceIdentity {
        val loaded = runCatching { rustCore.getLocalIdentity() }.getOrElse {
            return LocalDeviceIdentity(
                userNameId = "USER_UNAVAILABLE",
                displayAlias = defaultAlias,
                deviceName = resolvedPeerDeviceName(defaultDeviceName),
                fingerprintHex = "0".repeat(64)
            )
        }
        return seedDefaultDeviceNameIfNeeded(loaded)
    }

    private fun seedDefaultDeviceNameIfNeeded(identity: LocalDeviceIdentity): LocalDeviceIdentity {
        val seedName = resolvedPeerDeviceName(defaultDeviceName)
        val shouldSeed = isGenericFallbackDeviceName(identity.deviceName) &&
            seedName.isNotEmpty() &&
            seedName != identity.deviceName
        if (!shouldSeed) return identity
        return runCatching { rustCore.updateLocalDeviceName(seedName) }.getOrDefault(identity)
    }
}
