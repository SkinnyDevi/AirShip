package com.airship.corebridge

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import java.net.Inet4Address
import java.net.NetworkInterface

private val LocalHotspotInterfacePrefixes = listOf("ap", "swlan", "softap")

interface WifiConnectivityMonitoring {
    fun hasActiveWifi(): Boolean
    fun startObserving()
    fun stopObserving()
}

internal fun hasActiveLocalHotspotInterface(): Boolean = runCatching {
    val interfaces = NetworkInterface.getNetworkInterfaces() ?: return@runCatching false
    interfaces.toList().any { iface ->
        val name = iface.name.lowercase()
        val isHotspotInterface = LocalHotspotInterfacePrefixes.any { name.startsWith(it) }
        if (!isHotspotInterface || !iface.isUp || iface.isLoopback) return@any false
        iface.inetAddresses.toList().any { address ->
            address is Inet4Address && address.isSiteLocalAddress
        }
    }
}.getOrDefault(false)

class AndroidWifiConnectivityMonitor(
    context: Context,
    private val onWifiAvailable: () -> Unit,
    private val onWifiLinkChanged: () -> Unit,
    private val onWifiLost: () -> Unit
) : WifiConnectivityMonitoring {
    private val connectivityManager =
        context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
    private var registeredCallback: ConnectivityManager.NetworkCallback? = null
    private var lastKnownAddressSignature: String? = null

    override fun hasActiveWifi(): Boolean = hasActiveWifi(excludingNetwork = null)

    @Suppress("DEPRECATION")
    private fun hasActiveWifi(excludingNetwork: Network?): Boolean {
        val manager = connectivityManager ?: return true
        val activeNetwork = manager.activeNetwork
        if (activeNetwork != null && activeNetwork != excludingNetwork) {
            val capabilities = manager.getNetworkCapabilities(activeNetwork)
            if (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) return true
        }
        val hasOtherWifi = runCatching {
            manager.allNetworks.any { network ->
                network != excludingNetwork &&
                    manager.getNetworkCapabilities(network)
                        ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            }
        }.getOrDefault(false)
        if (hasOtherWifi) return true
        return excludingNetwork == null && hasActiveLocalHotspotInterface()
    }

    override fun startObserving() {
        val manager = connectivityManager ?: return
        if (registeredCallback != null) return
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()
        val callback = createNetworkCallback()
        registeredCallback = callback
        runCatching { manager.registerNetworkCallback(request, callback) }
    }

    override fun stopObserving() {
        val manager = connectivityManager ?: return
        val callback = registeredCallback ?: return
        registeredCallback = null
        lastKnownAddressSignature = null
        runCatching { manager.unregisterNetworkCallback(callback) }
    }

    private fun createNetworkCallback(): ConnectivityManager.NetworkCallback =
        object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = onWifiAvailable()

            override fun onLost(network: Network) {
                if (hasActiveWifi(excludingNetwork = network)) return
                lastKnownAddressSignature = null
                onWifiLost()
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                val signature = linkProperties.linkAddresses
                    .map { it.address.hostAddress.orEmpty() }
                    .sorted()
                    .joinToString(",")
                if (lastKnownAddressSignature != null && lastKnownAddressSignature != signature) {
                    onWifiLinkChanged()
                }
                lastKnownAddressSignature = signature
            }
        }
}
