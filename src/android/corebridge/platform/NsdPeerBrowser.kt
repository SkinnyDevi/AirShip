package com.airship.corebridge.platform

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import androidx.annotation.RequiresApi
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProtocolConstants
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import com.skdvcsm.airship.R
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import java.net.Inet4Address
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

private const val LEGACY_RESOLVE_TIMEOUT_MILLIS = 5_000L

data class DiscoveredLanPeer(
    val peer: PeerBridgeModel,
    val hostAddress: String,
    val port: Int
)

interface NsdPeerBrowsing {
    val discoveredPeers: StateFlow<List<DiscoveredLanPeer>>
    fun startBrowsing(
        localPeerId: String,
        localServiceNameProvider: () -> String?,
        onDiscoveryFailed: (reason: String, isRecoverable: Boolean) -> Unit
    )

    fun refreshBrowsing()
    fun stopBrowsing()
    fun findPeerEndpoint(peerIdentifier: String): DiscoveredLanPeer?
}

private fun NsdServiceInfo.readTxtAttribute(key: String): String? {
    val rawBytes = attributes[key] ?: return null
    return String(rawBytes, Charsets.UTF_8).takeIf { it.isNotBlank() }
}

private fun resolvePreferredHostAddress(info: NsdServiceInfo): String? {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        val addresses = info.hostAddresses
        val nonLoopbackIpv4 = addresses.firstOrNull { it is Inet4Address && !it.isLoopbackAddress }
        val fallback = addresses.firstOrNull { !it.isLinkLocalAddress && !it.isLoopbackAddress }
            ?: addresses.firstOrNull()
        return (nonLoopbackIpv4 ?: fallback)?.hostAddress?.substringBefore('%')
    }
    @Suppress("DEPRECATION")
    return info.host?.hostAddress?.substringBefore('%')
}

private fun mapResolvedServiceToPeer(
    resolved: NsdServiceInfo,
    localPeerId: String
): DiscoveredLanPeer? {
    val hostAddress = resolvePreferredHostAddress(resolved) ?: return null
    val peerId = resolved.readTxtAttribute(TransferProtocolConstants.TxtPeerIdKey)
        ?: resolved.serviceName
    if (peerId == localPeerId || resolved.port <= 0) return null
    val displayAlias = resolved.readTxtAttribute(TransferProtocolConstants.TxtAliasKey) ?: peerId
    val fingerprint = resolved.readTxtAttribute(TransferProtocolConstants.TxtFingerprintKey).orEmpty()
    val avatarEmoji = resolvedPeerAvatarEmoji(
        resolved.readTxtAttribute(TransferProtocolConstants.TxtAvatarKey)
    )
    val deviceName = resolvedPeerDeviceName(
        resolved.readTxtAttribute(TransferProtocolConstants.TxtDeviceNameKey)
    )
    return DiscoveredLanPeer(
        peer = PeerBridgeModel(
            identifier = peerId,
            displayAlias = displayAlias,
            fingerprintHex = fingerprint,
            isTrusted = false,
            isNearby = true,
            avatarEmoji = avatarEmoji,
            deviceName = deviceName
        ),
        hostAddress = hostAddress,
        port = resolved.port
    )
}

class NsdPeerBrowser(
    context: Context,
    private val multicastLockController: MulticastLockControlling = MulticastLockController(context),
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
) : NsdPeerBrowsing {
    private val appContext = context.applicationContext
    private val nsdManager =
        appContext.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val resolveMutex = Mutex()
    private val callbackExecutor = Executors.newSingleThreadExecutor()
    private val discoveredById = MutableStateFlow<Map<String, DiscoveredLanPeer>>(emptyMap())
    private val _discoveredPeers = MutableStateFlow<List<DiscoveredLanPeer>>(emptyList())
    override val discoveredPeers: StateFlow<List<DiscoveredLanPeer>> = _discoveredPeers.asStateFlow()

    private val activeInfoCallbacks = ConcurrentHashMap<String, NsdManager.ServiceInfoCallback>()

    @Volatile
    private var discoveryListener: NsdManager.DiscoveryListener? = null

    @Volatile
    private var activeLocalPeerId: String = ""

    @Volatile
    private var localServiceNameLookup: () -> String? = { null }

    @Volatile
    private var failureCallback: (String, Boolean) -> Unit = { _, _ -> }

    override fun startBrowsing(
        localPeerId: String,
        localServiceNameProvider: () -> String?,
        onDiscoveryFailed: (reason: String, isRecoverable: Boolean) -> Unit
    ) {
        stopBrowsing()
        activeLocalPeerId = localPeerId
        localServiceNameLookup = localServiceNameProvider
        failureCallback = onDiscoveryFailed
        multicastLockController.acquire()
        beginDiscoverySession()
    }

    override fun refreshBrowsing() {
        stopDiscoverySession()
        clearDiscoveredPeers()
        multicastLockController.acquire()
        beginDiscoverySession()
    }

    override fun stopBrowsing() {
        stopDiscoverySession()
        multicastLockController.release()
        clearDiscoveredPeers()
    }

    override fun findPeerEndpoint(peerIdentifier: String): DiscoveredLanPeer? =
        discoveredById.value[peerIdentifier]

    private fun beginDiscoverySession() {
        if (discoveryListener != null) return
        val listener = createDiscoveryListener()
        discoveryListener = listener
        runCatching {
            nsdManager.discoverServices(
                TransferProtocolConstants.ServiceType,
                NsdManager.PROTOCOL_DNS_SD,
                listener
            )
        }.onFailure { error ->
            discoveryListener = null
            failureCallback(error.message ?: appContext.getString(R.string.airship_failed_starting_nsd_discovery), true)
        }
    }

    private fun stopDiscoverySession() {
        unregisterAllServiceInfoCallbacks()
        val activeListener = discoveryListener ?: return
        discoveryListener = null
        runCatching { nsdManager.stopServiceDiscovery(activeListener) }
    }

    private fun clearDiscoveredPeers() {
        discoveredById.value = emptyMap()
        _discoveredPeers.value = emptyList()
    }

    private fun createDiscoveryListener(): NsdManager.DiscoveryListener =
        object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) = Unit
            override fun onServiceFound(serviceInfo: NsdServiceInfo) = handleServiceFound(serviceInfo)
            override fun onServiceLost(serviceInfo: NsdServiceInfo) = handleServiceLost(serviceInfo)
            override fun onDiscoveryStopped(serviceType: String) = Unit
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                stopDiscoverySession()
                failureCallback(appContext.getString(R.string.airship_nsd_discovery_failed_code_num, errorCode), true)
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
        }

    private fun handleServiceFound(serviceInfo: NsdServiceInfo) {
        val serviceName = serviceInfo.serviceName
        if (serviceName == activeLocalPeerId || serviceName == localServiceNameLookup()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            registerModernServiceInfoCallback(serviceInfo)
            return
        }
        scope.launch { resolveLegacySerialized(serviceInfo) }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun registerModernServiceInfoCallback(serviceInfo: NsdServiceInfo) {
        val serviceName = serviceInfo.serviceName
        if (activeInfoCallbacks.containsKey(serviceName)) return
        val callback = object : NsdManager.ServiceInfoCallback {
            override fun onServiceInfoCallbackRegistrationFailed(errorCode: Int) {
                activeInfoCallbacks.remove(serviceName)
            }

            override fun onServiceUpdated(updatedInfo: NsdServiceInfo) {
                upsertResolvedService(updatedInfo)
            }

            override fun onServiceLost() {
                activeInfoCallbacks.remove(serviceName)
                removePeerByServiceName(serviceName)
            }

            override fun onServiceInfoCallbackUnregistered() {
                activeInfoCallbacks.remove(serviceName)
            }
        }
        activeInfoCallbacks[serviceName] = callback
        runCatching {
            nsdManager.registerServiceInfoCallback(serviceInfo, callbackExecutor, callback)
        }.onFailure {
            activeInfoCallbacks.remove(serviceName)
        }
    }

    @Suppress("DEPRECATION")
    private suspend fun resolveLegacySerialized(serviceInfo: NsdServiceInfo) {
        resolveMutex.withLock {
            val resolvedDeferred = CompletableDeferred<NsdServiceInfo?>()
            val listener = object : NsdManager.ResolveListener {
                override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) {
                    resolvedDeferred.complete(null)
                }

                override fun onServiceResolved(resolved: NsdServiceInfo) {
                    resolvedDeferred.complete(resolved)
                }
            }
            runCatching { nsdManager.resolveService(serviceInfo, listener) }
                .onFailure { resolvedDeferred.complete(null) }
            val resolved = withTimeoutOrNull(LEGACY_RESOLVE_TIMEOUT_MILLIS) {
                resolvedDeferred.await()
            }
            if (resolved != null) {
                upsertResolvedService(resolved)
            }
        }
    }

    private fun upsertResolvedService(resolved: NsdServiceInfo) {
        val peerRecord = mapResolvedServiceToPeer(resolved, activeLocalPeerId) ?: return
        discoveredById.update { it + (peerRecord.peer.identifier to peerRecord) }
        _discoveredPeers.value = discoveredById.value.values.sortedBy { it.peer.displayAlias.lowercase() }
    }

    private fun handleServiceLost(serviceInfo: NsdServiceInfo) {
        unregisterSingleServiceInfoCallback(serviceInfo.serviceName)
        removePeerByServiceName(serviceInfo.serviceName)
    }

    private fun removePeerByServiceName(serviceName: String) {
        discoveredById.update { current ->
            current.filterNot { (peerId, record) ->
                peerId == serviceName || record.peer.displayAlias == serviceName
            }
        }
        _discoveredPeers.value = discoveredById.value.values.sortedBy { it.peer.displayAlias.lowercase() }
    }

    private fun unregisterSingleServiceInfoCallback(serviceName: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        val callback = activeInfoCallbacks.remove(serviceName) ?: return
        runCatching { nsdManager.unregisterServiceInfoCallback(callback) }
    }

    private fun unregisterAllServiceInfoCallbacks() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        val callbacks = activeInfoCallbacks.values.toList()
        activeInfoCallbacks.clear()
        callbacks.forEach { callback ->
            runCatching { nsdManager.unregisterServiceInfoCallback(callback) }
        }
    }
}

