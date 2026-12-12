package com.airship.domain.port.core

import com.airship.corebridge.PeerBridgeModel
import com.airship.domain.model.DomainResult
import kotlinx.coroutines.flow.Flow

interface PeerDirectoryPort {
    val peersStream: Flow<List<PeerBridgeModel>>

    fun setAuthenticatedSession(isAuthenticated: Boolean)
    suspend fun listPeers(): DomainResult<List<PeerBridgeModel>>
    suspend fun addPeer(peer: PeerBridgeModel): DomainResult<Unit>
    suspend fun removePeer(id: String): DomainResult<Boolean>
    suspend fun setPeerTrust(id: String, isTrusted: Boolean): DomainResult<Unit>
    suspend fun revokeCloudTrustSession(): DomainResult<Unit>
}
