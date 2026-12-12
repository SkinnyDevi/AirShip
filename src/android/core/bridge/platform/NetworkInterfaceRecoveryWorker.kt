package com.airship.corebridge

import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
import com.skdvcsm.airship.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

// -----------------------------------------------------------------------------
// 1. Policy, States & Backoff Helper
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

    val statusText: UiText
        get() = when (this) {
            Starting -> UiText.Resource(R.string.airship_starting_local_network)
            Active -> UiText.Resource(R.string.airship_wi_fi_hotspot_lan_active)
            WaitingForWifi -> UiText.Resource(R.string.airship_waiting_for_wi_fi_or_hotspot)
            is Reconnecting -> UiText.Resource(R.string.airship_reconnecting_local_network_attempt_num, attempt)
            is Failed -> UiText.Resource(R.string.airship_network_error_str, localizeRawErrorText(reason))
            Stopped -> UiText.Resource(R.string.airship_stopped)
        }

    val isHealthy: Boolean
        get() = this is Active

    val isRecoverableFailure: Boolean
        get() = this is Failed && isRecoverable

    val requiresRestartOnResume: Boolean
        get() = this is Failed || this is Stopped
}

fun computeRecoveryDelayMillis(attempt: Int, policy: NetworkRecoveryPolicy): Long {
    if (attempt <= 1) return policy.initialDelayMillis.coerceAtMost(policy.maximumDelayMillis)
    val exponentShift = (attempt - 1).coerceAtMost(10)
    val scaledDelay = policy.initialDelayMillis * (1L shl exponentShift)
    return scaledDelay.coerceAtMost(policy.maximumDelayMillis)
}

interface NetworkRecoveryTransport {
    suspend fun startTransport(): BridgeResult<Unit>
    suspend fun stopTransport()
}

// -----------------------------------------------------------------------------
// 2. Network Interface Recovery Worker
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
