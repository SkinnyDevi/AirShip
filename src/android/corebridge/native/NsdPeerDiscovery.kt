package com.airship.corebridge.nativelegacy

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import com.airship.corebridge.PeerBridgeModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

internal data class DiscoveredLanPeer(
    val peer: PeerBridgeModel,
    val hostAddress: String,
    val port: Int
)

private fun NsdServiceInfo.readTxtAttribute(key: String): String? {
    val rawBytes = attributes[key] ?: return null
    return String(rawBytes, Charsets.UTF_8).takeIf { it.isNotBlank() }
}

internal class NsdPeerDiscovery(
    context: Context,
    private val localPeerId: String,
    private val localAlias: String,
    private val localFingerprint: String,
    private val onTransportFailure: (reason: String, isRecoverable: Boolean) -> Unit = { _, _ -> }
) {
    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val wifiManager = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val discoveredById = MutableStateFlow<Map<String, DiscoveredLanPeer>>(emptyMap())
    private val _discoveredPeers = MutableStateFlow<List<DiscoveredLanPeer>>(emptyList())
    val discoveredPeers: StateFlow<List<DiscoveredLanPeer>> = _discoveredPeers.asStateFlow()

    private var multicastLock: WifiManager.MulticastLock? = null
    private var registrationListener: NsdManager.RegistrationListener? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var registeredServiceName: String? = null

    fun start(listeningPort: Int) {
        acquireMulticastLock()
        registerLocalService(listeningPort)
        startDiscovery()
    }

    fun refresh() {
        stopDiscoveryOnly()
        discoveredById.value = emptyMap()
        _discoveredPeers.value = emptyList()
        startDiscovery()
    }

    fun stop() {
        stopDiscoveryOnly()
        unregisterLocalService()
        releaseMulticastLock()
        discoveredById.value = emptyMap()
        _discoveredPeers.value = emptyList()
    }

    fun findPeerEndpoint(peerIdentifier: String): DiscoveredLanPeer? =
        discoveredById.value[peerIdentifier]

    private fun acquireMulticastLock() {
        if (multicastLock?.isHeld == true) return
        val lock = wifiManager?.createMulticastLock("AirShipMdnsLock") ?: return
        lock.setReferenceCounted(false)
        runCatching { lock.acquire() }
        multicastLock = lock
    }

    private fun releaseMulticastLock() {
        val activeLock = multicastLock ?: return
        multicastLock = null
        if (activeLock.isHeld) {
            runCatching { activeLock.release() }
        }
    }

    private fun registerLocalService(listeningPort: Int) {
        unregisterLocalService()
        val serviceInfo = NsdServiceInfo().apply {
            serviceName = localPeerId
            serviceType = NativeWireProtocolConstants.ServiceType
            port = listeningPort
            setAttribute(NativeWireProtocolConstants.TxtPeerIdKey, localPeerId)
            setAttribute(NativeWireProtocolConstants.TxtAliasKey, localAlias)
            setAttribute(NativeWireProtocolConstants.TxtFingerprintKey, localFingerprint)
            setAttribute(NativeWireProtocolConstants.TxtVersionKey, NativeWireProtocolConstants.ProtocolVersion)
        }
        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) {
                registeredServiceName = info.serviceName
            }
            override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) {
                onTransportFailure("NSD registration failed (code $errorCode)", true)
            }
            override fun onServiceUnregistered(info: NsdServiceInfo) = Unit
            override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) = Unit
        }
        registrationListener = listener
        runCatching { nsdManager.registerService(serviceInfo, NsdManager.PROTOCOL_DNS_SD, listener) }
    }

    private fun unregisterLocalService() {
        val activeListener = registrationListener ?: return
        registrationListener = null
        runCatching { nsdManager.unregisterService(activeListener) }
    }

    private fun startDiscovery() {
        if (discoveryListener != null) return
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) = Unit
            override fun onServiceFound(serviceInfo: NsdServiceInfo) = handleServiceFound(serviceInfo)
            override fun onServiceLost(serviceInfo: NsdServiceInfo) = handleServiceLost(serviceInfo)
            override fun onDiscoveryStopped(serviceType: String) = Unit
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                stopDiscoveryOnly()
                onTransportFailure("NSD discovery failed (code $errorCode)", true)
            }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
        }
        discoveryListener = listener
        runCatching {
            nsdManager.discoverServices(
                NativeWireProtocolConstants.ServiceType,
                NsdManager.PROTOCOL_DNS_SD,
                listener
            )
        }
    }

    private fun stopDiscoveryOnly() {
        val activeListener = discoveryListener ?: return
        discoveryListener = null
        runCatching { nsdManager.stopServiceDiscovery(activeListener) }
    }

    private fun handleServiceFound(serviceInfo: NsdServiceInfo) {
        if (serviceInfo.serviceName == registeredServiceName || serviceInfo.serviceName == localPeerId) return
        resolveDiscoveredService(serviceInfo)
    }

    @Suppress("DEPRECATION")
    private fun resolveDiscoveredService(serviceInfo: NsdServiceInfo) {
        val resolveListener = object : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) = Unit
            override fun onServiceResolved(resolved: NsdServiceInfo) = upsertResolvedPeer(resolved)
        }
        runCatching { nsdManager.resolveService(serviceInfo, resolveListener) }
    }

    @Suppress("DEPRECATION")
    private fun upsertResolvedPeer(resolved: NsdServiceInfo) {
        val hostAddress = resolved.host?.hostAddress ?: return
        val peerId = resolved.readTxtAttribute(NativeWireProtocolConstants.TxtPeerIdKey) ?: resolved.serviceName
        if (peerId == localPeerId) return
        val displayAlias = resolved.readTxtAttribute(NativeWireProtocolConstants.TxtAliasKey) ?: peerId
        val fingerprint = resolved.readTxtAttribute(NativeWireProtocolConstants.TxtFingerprintKey).orEmpty()
        val peerRecord = DiscoveredLanPeer(
            peer = PeerBridgeModel(peerId, displayAlias, fingerprint, isTrusted = false),
            hostAddress = hostAddress,
            port = resolved.port
        )
        discoveredById.update { it + (peerId to peerRecord) }
        _discoveredPeers.value = discoveredById.value.values.sortedBy { it.peer.displayAlias.lowercase() }
    }

    private fun handleServiceLost(serviceInfo: NsdServiceInfo) {
        val lostName = serviceInfo.serviceName
        discoveredById.update { current ->
            current.filterNot { (peerId, record) ->
                peerId == lostName || record.peer.displayAlias == lostName
            }
        }
        _discoveredPeers.value = discoveredById.value.values.sortedBy { it.peer.displayAlias.lowercase() }
    }
}
