package com.airship.corebridge

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.net.Inet4Address
import java.net.NetworkInterface

// -----------------------------------------------------------------------------
// 1. Constants, Policy & Android Network States
// -----------------------------------------------------------------------------

data class NetworkRecoveryPolicy(
    val initialDelayMillis: Long,
    val maximumDelayMillis: Long,
    val maxConsecutiveAttempts: Int
) {
    companion object {
        val Standard = NetworkRecoveryPolicy(
            initialDelayMillis = 500L,
            maximumDelayMillis = 15_000L,
            maxConsecutiveAttempts = 5
        )
    }
}

sealed class NetworkInterfaceState {
    data object Starting : NetworkInterfaceState()
    data object Active : NetworkInterfaceState()
    data object WaitingForWifi : NetworkInterfaceState()
    data class Reconnecting(val attempt: Int) : NetworkInterfaceState()
    data class Failed(val reason: String, val isRecoverable: Boolean) : NetworkInterfaceState()
    data object Stopped : NetworkInterfaceState()

    val statusDescription: String
        get() = when (this) {
            Starting -> "Starting Local Network..."
            Active -> "Wi-Fi / Hotspot LAN Active"
            WaitingForWifi -> "Waiting for Wi-Fi or Hotspot"
            is Reconnecting -> "Reconnecting Local Network (Attempt $attempt)..."
            is Failed -> "Network Error: $reason"
            Stopped -> "Stopped"
        }

    val isHealthy: Boolean
        get() = this is Active

    val isRecoverableFailure: Boolean
        get() = this is Failed && isRecoverable

    val requiresRestartOnResume: Boolean
        get() = this is Failed || this is Stopped
}

// -----------------------------------------------------------------------------
// 2. Pure Exponential Backoff Helper
// -----------------------------------------------------------------------------

fun computeRecoveryDelayMillis(attempt: Int, policy: NetworkRecoveryPolicy): Long {
    if (attempt <= 1) return policy.initialDelayMillis.coerceAtMost(policy.maximumDelayMillis)
    val exponentShift = (attempt - 1).coerceAtMost(10)
    val scaledDelay = policy.initialDelayMillis * (1L shl exponentShift)
    return scaledDelay.coerceAtMost(policy.maximumDelayMillis)
}

// -----------------------------------------------------------------------------
// 3. Transport Abstraction (DIP)
// -----------------------------------------------------------------------------

interface NetworkRecoveryTransport {
    suspend fun startTransport(): BridgeResult<Unit>
    suspend fun stopTransport()
}

// -----------------------------------------------------------------------------
// 4. Android Wi-Fi Connectivity Monitor (ConnectivityManager.NetworkCallback)
// -----------------------------------------------------------------------------

private val LocalLanInterfacePrefixes = listOf("wlan", "ap", "swlan", "softap", "p2p", "eth")

internal fun hasActiveLocalLanOrHotspotInterface(): Boolean = runCatching {
    val interfaces = NetworkInterface.getNetworkInterfaces() ?: return@runCatching false
    interfaces.toList().any { iface ->
        val name = iface.name.lowercase()
        val isLanInterface = LocalLanInterfacePrefixes.any { name.startsWith(it) }
        if (!isLanInterface || !iface.isUp || iface.isLoopback) return@any false
        iface.inetAddresses.toList().any { address ->
            address is Inet4Address && address.isSiteLocalAddress
        }
    }
}.getOrDefault(false)

internal class AndroidWifiConnectivityMonitor(
    context: Context,
    private val onWifiAvailable: () -> Unit,
    private val onWifiLinkChanged: () -> Unit,
    private val onWifiLost: () -> Unit
) {
    private val connectivityManager =
        context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
    private var registeredCallback: ConnectivityManager.NetworkCallback? = null
    private var lastKnownAddressSignature: String? = null

    fun hasActiveWifi(): Boolean {
        val manager = connectivityManager ?: return true
        val activeNetwork = manager.activeNetwork
        val capabilities = activeNetwork?.let { manager.getNetworkCapabilities(it) }
        if (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) return true
        return hasActiveLocalLanOrHotspotInterface()
    }

    fun startObserving() {
        val manager = connectivityManager ?: return
        if (registeredCallback != null) return
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = onWifiAvailable()
            override fun onLost(network: Network) {
                if (!hasActiveWifi()) {
                    lastKnownAddressSignature = null
                    onWifiLost()
                }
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
        registeredCallback = callback
        runCatching { manager.registerNetworkCallback(request, callback) }
    }

    fun stopObserving() {
        val manager = connectivityManager ?: return
        val callback = registeredCallback ?: return
        registeredCallback = null
        lastKnownAddressSignature = null
        runCatching { manager.unregisterNetworkCallback(callback) }
    }
}

// -----------------------------------------------------------------------------
// 5. Network Interface Recovery Worker Orchestrator
// -----------------------------------------------------------------------------

class NetworkInterfaceRecoveryWorker(
    private val transport: NetworkRecoveryTransport,
    private val scope: CoroutineScope,
    private val policy: NetworkRecoveryPolicy = NetworkRecoveryPolicy.Standard
) {
    private val _stateFlow = MutableStateFlow<NetworkInterfaceState>(NetworkInterfaceState.Stopped)
    val stateFlow: StateFlow<NetworkInterfaceState> = _stateFlow.asStateFlow()

    private var consecutiveFailures: Int = 0
    private var scheduledRetryJob: Job? = null
    private var isStarted: Boolean = false

    suspend fun start(): BridgeResult<Unit> {
        isStarted = true
        cancelScheduledRetry()
        _stateFlow.value = NetworkInterfaceState.Starting
        return attemptTransportStart()
    }

    suspend fun stop() {
        isStarted = false
        cancelScheduledRetry()
        consecutiveFailures = 0
        transport.stopTransport()
        _stateFlow.value = NetworkInterfaceState.Stopped
    }

    suspend fun handleWifiLost() {
        if (!isStarted) return
        cancelScheduledRetry()
        consecutiveFailures = 0
        transport.stopTransport()
        _stateFlow.value = NetworkInterfaceState.WaitingForWifi
    }

    suspend fun handleWifiAvailable(): BridgeResult<Unit> {
        if (!isStarted) return BridgeResult.Success(Unit)
        if (_stateFlow.value is NetworkInterfaceState.Active) return BridgeResult.Success(Unit)
        consecutiveFailures = 0
        return start()
    }

    suspend fun handleWifiLinkChanged(): BridgeResult<Unit> {
        if (!isStarted) return BridgeResult.Success(Unit)
        consecutiveFailures = 0
        transport.stopTransport()
        return start()
    }

    fun handleTransportFailure(reason: String, isRecoverable: Boolean) {
        if (!isStarted) return
        if (!isRecoverable) {
            cancelScheduledRetry()
            _stateFlow.value = NetworkInterfaceState.Failed(reason, isRecoverable = false)
            return
        }
        scheduleNextRecoveryAttempt(reason)
    }

    suspend fun handleAppForegrounded(): BridgeResult<Unit> {
        if (!isStarted) return BridgeResult.Success(Unit)
        if (!_stateFlow.value.requiresRestartOnResume) return BridgeResult.Success(Unit)
        consecutiveFailures = 0
        return start()
    }

    suspend fun triggerManualRecovery(): BridgeResult<Unit> {
        isStarted = true
        consecutiveFailures = 0
        transport.stopTransport()
        return start()
    }

    private suspend fun attemptTransportStart(): BridgeResult<Unit> {
        return when (val result = transport.startTransport()) {
            is BridgeResult.Success -> {
                consecutiveFailures = 0
                _stateFlow.value = NetworkInterfaceState.Active
                result
            }
            is BridgeResult.Failure -> {
                _stateFlow.value = NetworkInterfaceState.Failed(result.message, isRecoverable = true)
                result
            }
        }
    }

    private fun scheduleNextRecoveryAttempt(failureReason: String) {
        val nextAttempt = consecutiveFailures + 1
        if (nextAttempt > policy.maxConsecutiveAttempts) {
            _stateFlow.value = NetworkInterfaceState.Failed(failureReason, isRecoverable = true)
            return
        }
        consecutiveFailures = nextAttempt
        _stateFlow.value = NetworkInterfaceState.Reconnecting(nextAttempt)
        launchDelayedRecovery(nextAttempt, failureReason)
    }

    private fun launchDelayedRecovery(attempt: Int, failureReason: String) {
        cancelScheduledRetry()
        val delayMillis = computeRecoveryDelayMillis(attempt, policy)
        scheduledRetryJob = scope.launch {
            delay(delayMillis)
            transport.stopTransport()
            val result = transport.startTransport()
            if (result is BridgeResult.Success) {
                consecutiveFailures = 0
                _stateFlow.value = NetworkInterfaceState.Active
            } else {
                scheduleNextRecoveryAttempt(failureReason)
            }
        }
    }

    private fun cancelScheduledRetry() {
        scheduledRetryJob?.cancel()
        scheduledRetryJob = null
    }
}
