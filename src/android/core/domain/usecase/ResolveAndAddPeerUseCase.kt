package com.airship.domain.usecase

import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.domain.model.AirShipDomainError
import com.airship.domain.model.DomainResult
import com.airship.domain.model.ResolvedPeerAdditionResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.core.PeerDirectoryPort
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.PeerDirectoryEntry
import com.airship.features.auth.PeerDirectoryLookingUp
import com.airship.features.auth.TrustedContactRecord

private const val PLACEHOLDER_PEER_FINGERPRINT_HEX =
    "0000000000000000000000000000000000000000000000000000000000000000"

private fun isMeaningfulDirectoryAlias(alias: String, peerId: String): Boolean {
    val trimmed = alias.trim()
    return trimmed.isNotEmpty() && !trimmed.equals(peerId, ignoreCase = true)
}

private fun resolvedPeerAlias(
    entry: PeerDirectoryEntry,
    existingPeer: PeerBridgeModel?
): String {
    if (isMeaningfulDirectoryAlias(entry.displayAlias, entry.userNameId)) {
        return entry.displayAlias.trim()
    }
    if (existingPeer != null && isMeaningfulDirectoryAlias(existingPeer.displayAlias, entry.userNameId)) {
        return existingPeer.displayAlias
    }
    val trimmedEntryAlias = entry.displayAlias.trim()
    return trimmedEntryAlias.ifEmpty { entry.userNameId }
}

class ResolveAndAddPeerUseCase(
    private val identityPort: LocalIdentityPort,
    private val peerDirectoryPort: PeerDirectoryPort,
    private val peerDirectoryLookup: PeerDirectoryLookingUp? = null,
    private val onSyncUpsertContact: suspend (TrustedContactRecord) -> Unit = {}
) {
    suspend fun execute(
        identifier: String,
        existingPeers: List<PeerBridgeModel>
    ): DomainResult<ResolvedPeerAdditionResult> {
        val trimmedId = identifier.trim()
        if (trimmedId.isEmpty()) {
            return DomainResult.Failure(AirShipDomainError.InvalidInput("Peer identifier cannot be empty."))
        }
        val localId = identityPort.currentIdentity().userNameId.trim()
        if (localId.isNotEmpty() && trimmedId.equals(localId, ignoreCase = true)) {
            return DomainResult.Failure(
                AirShipDomainError.InvalidInput("You cannot add your own device to the trust list.")
            )
        }
        val existingPeer = existingPeers.firstOrNull { it.identifier.equals(trimmedId, ignoreCase = true) }
        val result = persistResolvedPeer(trimmedId, existingPeer)
        if (result is DomainResult.Success) {
            onSyncUpsertContact(result.value.contactRecord)
        }
        return result
    }

    private suspend fun persistResolvedPeer(
        identifier: String,
        existingPeer: PeerBridgeModel?
    ): DomainResult<ResolvedPeerAdditionResult> {
        val lookupEntry = lookupDirectoryPeerIfAvailable(identifier, existingPeer)
            ?: return addFallbackPeer(identifier, existingPeer)
        return when (lookupEntry) {
            is DomainResult.Failure -> lookupEntry
            is DomainResult.Success -> {
                val entry = lookupEntry.value
                if (entry != null) addDirectoryPeer(entry, existingPeer)
                else addFallbackPeer(identifier, existingPeer)
            }
        }
    }

    private suspend fun lookupDirectoryPeerIfAvailable(
        identifier: String,
        existingPeer: PeerBridgeModel?
    ): DomainResult<PeerDirectoryEntry?>? {
        val lookup = peerDirectoryLookup ?: return null
        return when (val result = lookup.lookupPeer(identifier)) {
            is DeviceRegistryResult.Success -> DomainResult.Success(result.value)
            is DeviceRegistryResult.Failure -> {
                if (existingPeer != null) DomainResult.Success(null)
                else DomainResult.Failure(AirShipDomainError.Unknown(result.message))
            }
        }
    }

    private suspend fun addDirectoryPeer(
        entry: PeerDirectoryEntry,
        existingPeer: PeerBridgeModel?
    ): DomainResult<ResolvedPeerAdditionResult> {
        val alias = resolvedPeerAlias(entry, existingPeer)
        val deviceName = entry.deviceName.ifEmpty { existingPeer?.deviceName.orEmpty() }
        val emoji = resolvedPeerAvatarEmoji(entry.avatarEmoji)
        val peer = PeerBridgeModel(
            identifier = entry.userNameId,
            displayAlias = alias,
            fingerprintHex = entry.fingerprintHex,
            isTrusted = true,
            isSaved = true,
            avatarEmoji = emoji,
            deviceName = deviceName
        )
        return when (val addResult = peerDirectoryPort.addPeer(peer)) {
            is DomainResult.Failure -> addResult
            is DomainResult.Success -> DomainResult.Success(
                ResolvedPeerAdditionResult(
                    contactRecord = TrustedContactRecord(
                        peerIdentifier = entry.userNameId,
                        displayAlias = alias,
                        deviceName = deviceName,
                        avatarEmoji = emoji,
                        fingerprintHex = entry.fingerprintHex,
                        isTrusted = true,
                        linkedUid = entry.ownerUid
                    ),
                    wasDirectoryResolved = true
                )
            )
        }
    }

    private suspend fun addFallbackPeer(
        identifier: String,
        existingPeer: PeerBridgeModel?
    ): DomainResult<ResolvedPeerAdditionResult> {
        val peer = if (existingPeer != null) {
            existingPeer.copy(isTrusted = true, isSaved = true)
        } else {
            PeerBridgeModel(
                identifier = identifier,
                displayAlias = identifier,
                fingerprintHex = PLACEHOLDER_PEER_FINGERPRINT_HEX,
                isTrusted = true,
                isSaved = true
            )
        }
        return when (val addResult = peerDirectoryPort.addPeer(peer)) {
            is DomainResult.Failure -> addResult
            is DomainResult.Success -> DomainResult.Success(
                ResolvedPeerAdditionResult(
                    contactRecord = TrustedContactRecord(
                        peerIdentifier = peer.identifier,
                        displayAlias = peer.displayAlias,
                        deviceName = peer.deviceName,
                        avatarEmoji = peer.avatarEmoji,
                        fingerprintHex = peer.fingerprintHex,
                        isTrusted = true
                    ),
                    wasDirectoryResolved = false
                )
            )
        }
    }
}
