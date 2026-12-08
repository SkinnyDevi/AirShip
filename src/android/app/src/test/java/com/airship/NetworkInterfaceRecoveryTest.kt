package com.airship

import com.airship.corebridge.BridgeResult
import com.airship.corebridge.NetworkInterfaceRecoveryWorker
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.NetworkRecoveryPolicy
import com.airship.corebridge.NetworkRecoveryTransport
import com.airship.corebridge.computeRecoveryDelayMillis
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class NetworkInterfaceRecoveryTest {

    @Test
    fun testExponentialBackoffDelayCalculationAndCap() {
        val policy = NetworkRecoveryPolicy(
            initialDelayMillis = 250L,
            maximumDelayMillis = 1_500L,
            maxConsecutiveAttempts = 5
        )
        assertEquals(250L, computeRecoveryDelayMillis(0, policy))
        assertEquals(250L, computeRecoveryDelayMillis(1, policy))
        assertEquals(500L, computeRecoveryDelayMillis(2, policy))
        assertEquals(1_000L, computeRecoveryDelayMillis(3, policy))
        assertEquals(1_500L, computeRecoveryDelayMillis(4, policy))
        assertEquals(1_500L, computeRecoveryDelayMillis(10, policy))
    }

    @Test
    fun testWifiLostTransitionsToWaitingAndRecoversWhenWifiReturns() = runTest {
        var stopCalls = 0
        var startCalls = 0
        val transport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> {
                startCalls += 1
                return BridgeResult.Success(Unit)
            }

            override suspend fun stopTransport() {
                stopCalls += 1
            }
        }
        val worker = NetworkInterfaceRecoveryWorker(transport, backgroundScope)
        worker.start()
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)

        worker.handleWifiLost()
        assertEquals(NetworkInterfaceState.WaitingForWifi, worker.stateFlow.value)
        assertEquals(1, stopCalls)

        worker.handleWifiAvailable()
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)
        assertEquals(2, startCalls)
    }

    @Test
    fun testWifiLinkChangeRestartsTransportCleanly() = runTest {
        var stopCalls = 0
        var startCalls = 0
        val transport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> {
                startCalls += 1
                return BridgeResult.Success(Unit)
            }

            override suspend fun stopTransport() {
                stopCalls += 1
            }
        }
        val worker = NetworkInterfaceRecoveryWorker(transport, backgroundScope)
        worker.start()
        worker.handleWifiLinkChanged()

        assertEquals(1, stopCalls)
        assertEquals(2, startCalls)
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)
    }

    @Test
    fun testRecoverableFailureExhaustsMaxAttemptsThenTransitionsToFailed() = runTest {
        val policy = NetworkRecoveryPolicy(
            initialDelayMillis = 50L,
            maximumDelayMillis = 200L,
            maxConsecutiveAttempts = 2
        )
        var shouldFail = false
        val transport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> =
                if (shouldFail) BridgeResult.Failure("NSD busy") else BridgeResult.Success(Unit)

            override suspend fun stopTransport() = Unit
        }
        val worker = NetworkInterfaceRecoveryWorker(transport, backgroundScope, policy)
        worker.start()
        assertTrue(worker.stateFlow.value.isHealthy)

        shouldFail = true
        worker.handleTransportFailure("NSD busy", isRecoverable = true)
        assertEquals(NetworkInterfaceState.Reconnecting(1), worker.stateFlow.value)

        advanceTimeBy(60L)
        assertEquals(NetworkInterfaceState.Reconnecting(2), worker.stateFlow.value)

        advanceTimeBy(120L)
        assertTrue(worker.stateFlow.value is NetworkInterfaceState.Failed)
        assertTrue(worker.stateFlow.value.isRecoverableFailure)

        shouldFail = false
        worker.handleAppForegrounded()
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)
    }

    @Test
    fun testNonRecoverableFailureDoesNotRetry() = runTest {
        val transport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> = BridgeResult.Success(Unit)
            override suspend fun stopTransport() = Unit
        }
        val worker = NetworkInterfaceRecoveryWorker(transport, backgroundScope)
        worker.start()

        worker.handleTransportFailure("Permission denied", isRecoverable = false)
        assertTrue(worker.stateFlow.value is NetworkInterfaceState.Failed)
        assertFalse(worker.stateFlow.value.isRecoverableFailure)
    }
}
