package com.airship.domain.port.core

import com.airship.corebridge.NetworkInterfaceState
import com.airship.domain.model.DomainResult
import kotlinx.coroutines.flow.StateFlow

interface NetworkTransportPort {
    val networkStateStream: StateFlow<NetworkInterfaceState>

    fun currentNetworkState(): NetworkInterfaceState
    suspend fun start(): DomainResult<Unit>
    suspend fun stop(): DomainResult<Unit>
    suspend fun restart(): DomainResult<Unit>
    suspend fun refreshDiscovery(): DomainResult<Unit>
    suspend fun handleAppForegrounded(): DomainResult<Unit>
}
