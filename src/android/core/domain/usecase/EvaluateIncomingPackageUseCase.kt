package com.airship.domain.usecase

import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.domain.model.DomainResult
import com.airship.domain.model.IncomingPackageDecision
import com.airship.domain.port.core.PeerDirectoryPort
import com.airship.features.auth.AuthSessionProvider

private fun isPeerMatchingIncomingOffer(
    peer: PeerBridgeModel,
    offer: IncomingPackageBridgeModel
): Boolean {
    if (!peer.isTrusted) return false
    val offerFingerprint = offer.senderFingerprintHex.trim()
    val peerFingerprint = peer.fingerprintHex.trim()
    if (offerFingerprint.isNotEmpty() && peerFingerprint.isNotEmpty()) {
        return offerFingerprint.equals(peerFingerprint, ignoreCase = true)
    }
    if (offerFingerprint.isNotEmpty()) return false
    return peer.identifier == offer.senderIdentifier
}

class EvaluateIncomingPackageUseCase(
    private val authSessionProvider: AuthSessionProvider?,
    private val peerDirectoryPort: PeerDirectoryPort
) {
    suspend fun evaluate(
        offer: IncomingPackageBridgeModel,
        fallbackPeers: List<PeerBridgeModel> = emptyList()
    ): IncomingPackageDecision {
        if (authSessionProvider?.currentSession?.isAuthenticated != true) {
            return IncomingPackageDecision.RequireManualApproval
        }
        val peers = when (val result = peerDirectoryPort.listPeers()) {
            is DomainResult.Success -> result.value
            is DomainResult.Failure -> fallbackPeers
        }
        val isTrusted = peers.any { isPeerMatchingIncomingOffer(it, offer) }
        return if (isTrusted) {
            IncomingPackageDecision.AutoDownload
        } else {
            IncomingPackageDecision.RequireManualApproval
        }
    }
}
