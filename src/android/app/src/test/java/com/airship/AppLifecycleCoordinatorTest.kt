package com.airship

import com.airship.corebridge.NetworkInterfaceState
import com.airship.domain.lifecycle.AppLifecycleCoordinator
import com.airship.domain.model.AppLifecyclePhase
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.NetworkTransportPort
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private class FakeNetworkTransportPort : NetworkTransportPort {
    private val _state = MutableStateFlow<NetworkInterfaceState>(NetworkInterfaceState.Stopped)
    override val networkStateStream: StateFlow<NetworkInterfaceState> = _state.asStateFlow()

    var startCount = 0
    var stopCount = 0
    var restartCount = 0
    var refreshCount = 0
    var foregroundCount = 0

    override fun currentNetworkState(): NetworkInterfaceState = _state.value

    override suspend fun start(): DomainResult<Unit> {
        startCount += 1
        _state.value = NetworkInterfaceState.Active
        return DomainResult.Success(Unit)
    }

    override suspend fun stop(): DomainResult<Unit> {
        stopCount += 1
        _state.value = NetworkInterfaceState.Stopped
        return DomainResult.Success(Unit)
    }

    override suspend fun restart(): DomainResult<Unit> {
        restartCount += 1
        _state.value = NetworkInterfaceState.Active
        return DomainResult.Success(Unit)
    }

    override suspend fun refreshDiscovery(): DomainResult<Unit> {
        refreshCount += 1
        return DomainResult.Success(Unit)
    }

    override suspend fun handleAppForegrounded(): DomainResult<Unit> {
        foregroundCount += 1
        return DomainResult.Success(Unit)
    }
}

class AppLifecycleCoordinatorTest {

    @Test
    fun `initial foreground starts transport and triggers session check`() = runTest {
        val transport = FakeNetworkTransportPort()
        var sessionChecks = 0
        val coordinator = AppLifecycleCoordinator(
            networkTransport = transport,
            onForegroundSessionCheck = { sessionChecks += 1 }
        )

        coordinator.handlePhaseChange(AppLifecyclePhase.Foreground)

        assertEquals(1, transport.startCount)
        assertEquals(0, transport.foregroundCount)
        assertEquals(1, sessionChecks)
    }

    @Test
    fun `background stops transport and returning to foreground restarts it`() = runTest {
        val transport = FakeNetworkTransportPort()
        var sessionChecks = 0
        val coordinator = AppLifecycleCoordinator(
            networkTransport = transport,
            onForegroundSessionCheck = { sessionChecks += 1 }
        )

        coordinator.handlePhaseChange(AppLifecyclePhase.Foreground)
        coordinator.handlePhaseChange(AppLifecyclePhase.Background)
        coordinator.handlePhaseChange(AppLifecyclePhase.Foreground)

        assertEquals(2, transport.startCount)
        assertEquals(1, transport.stopCount)
        assertEquals(2, sessionChecks)
    }

    @Test
    fun `repeated foreground without background invokes handleAppForegrounded`() = runTest {
        val transport = FakeNetworkTransportPort()
        val coordinator = AppLifecycleCoordinator(networkTransport = transport)

        coordinator.handlePhaseChange(AppLifecyclePhase.Foreground)
        coordinator.handlePhaseChange(AppLifecyclePhase.Inactive)
        coordinator.handlePhaseChange(AppLifecyclePhase.Foreground)

        assertEquals(1, transport.startCount)
        assertEquals(1, transport.foregroundCount)
        assertEquals(0, transport.stopCount)
    }
}
