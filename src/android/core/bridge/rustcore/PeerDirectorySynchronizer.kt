package com.airship.corebridge.rustcore

import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.platform.NsdPeerBrowsing
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine

private val PLACEHOLDER_FINGERPRINT_HEX = "0".repeat(64)

internal data class StoredPeerMetadataUpdate(
    val alias: String,
    val fingerprintHex: String,
    val avatarEmoji: String,
    val deviceName: String
)

// -----------------------------------------------------------------------------
// 1. Pure Peer Merging & Metadata Sync Helpers (iOS Parity)
// -----------------------------------------------------------------------------

internal fun refreshedStoredPeerFingerprint(
    storedFingerprint: String,
    discoveredFingerprint: String
): String? {
    val trimmedStored = storedFingerprint.trim()
    val trimmedDiscovered = discoveredFingerprint.trim()
    if (trimmedStored.equals(trimmedDiscovered, ignoreCase = true)) {
        return trimmedStored
    }
    val isPlaceholder = trimmedStored.isEmpty() || trimmedStored == PLACEHOLDER_FINGERPRINT_HEX
    if (isPlaceholder && trimmedDiscovered.length == 64) {
        return trimmedDiscovered
    }
    return null
}

internal fun resolvedPeerMetadataUpdate(
    storedPeer: PeerBridgeModel,
    discoveredPeer: PeerBridgeModel
): StoredPeerMetadataUpdate? {
    val trimmedAlias = discoveredPeer.displayAlias.trim()
    val isMeaningfulAlias = trimmedAlias.isNotEmpty() &&
        !trimmedAlias.equals(discoveredPeer.identifier, ignoreCase = true)
    val nextAlias = if (isMeaningfulAlias) trimmedAlias else storedPeer.displayAlias
    val nextEmoji = resolvedPeerAvatarEmoji(discoveredPeer.avatarEmoji)
    val discoveredDeviceName = resolvedPeerDeviceName(discoveredPeer.deviceName)
    val nextDeviceName = discoveredDeviceName.ifEmpty { storedPeer.deviceName }
    val hasChanged = nextAlias != storedPeer.displayAlias ||
        nextEmoji != storedPeer.avatarEmoji ||
        nextDeviceName != storedPeer.deviceName
    if (!hasChanged) return null

    val resolvedFingerprint = refreshedStoredPeerFingerprint(
        storedFingerprint = storedPeer.fingerprintHex,
        discoveredFingerprint = discoveredPeer.fingerprintHex
    ) ?: return null

    return StoredPeerMetadataUpdate(nextAlias, resolvedFingerprint, nextEmoji, nextDeviceName)
}

internal fun mergeRustAndDiscoveredPeers(
    discovered: List<PeerBridgeModel>,
    stored: List<PeerBridgeModel>
): List<PeerBridgeModel> {
    val storedById = stored.associateBy { it.identifier }
    val merged = linkedMapOf<String, PeerBridgeModel>()
    discovered.forEach { peer ->
        val saved = storedById[peer.identifier]
        val resolvedDeviceName = resolvedPeerDeviceName(peer.deviceName)
            .ifEmpty { saved?.deviceName.orEmpty() }
        merged[peer.identifier] = peer.copy(
            isTrusted = saved?.isTrusted ?: peer.isTrusted,
            isNearby = true,
            isSaved = saved != null,
            avatarEmoji = resolvedPeerAvatarEmoji(peer.avatarEmoji),
            deviceName = resolvedDeviceName
        )
    }
    stored.forEach { savedPeer ->
        if (!merged.containsKey(savedPeer.identifier)) {
            merged[savedPeer.identifier] = savedPeer.copy(isNearby = false, isSaved = true)
        }
    }
    return merged.values.sortedBy { it.displayAlias.lowercase() }
}

// -----------------------------------------------------------------------------
// 2. Peer Directory Synchronizer (Repository Pattern — Single Responsibility)
// -----------------------------------------------------------------------------

internal class PeerDirectorySynchronizer(
    private val rustCore: RustCoreControlling,
    private val peerBrowser: NsdPeerBrowsing
) {
    private val storedPeersFlow = MutableStateFlow(loadStoredPeersSafely())

    fun observePeers(): Flow<List<PeerBridgeModel>> =
        combine(peerBrowser.discoveredPeers, storedPeersFlow) { lanPeers, storedPeers ->
            val discoveredModels = lanPeers.map { it.peer }
            syncDiscoveredMetadataIntoStore(discoveredModels, storedPeers)
            mergeRustAndDiscoveredPeers(discoveredModels, storedPeersFlow.value)
        }

    fun listMergedPeers(): List<PeerBridgeModel> {
        val stored = rustCore.listAllPeers()
        storedPeersFlow.value = stored
        val discoveredModels = peerBrowser.discoveredPeers.value.map { it.peer }
        syncDiscoveredMetadataIntoStore(discoveredModels, stored)
        return mergeRustAndDiscoveredPeers(discoveredModels, storedPeersFlow.value)
    }

    fun setPeerTrust(peerIdentifier: String, isTrusted: Boolean) {
        try {
            rustCore.setPeerTrustStatus(peerIdentifier, isTrusted)
        } catch (_: CoreBridgeError.PeerNotFound) {
            val discovered = peerBrowser.findPeerEndpoint(peerIdentifier)?.peer
                ?: throw CoreBridgeError.PeerNotFound(peerIdentifier)
            rustCore.addPeer(
                identifier = discovered.identifier,
                alias = discovered.displayAlias,
                fingerprintHex = discovered.fingerprintHex.ifBlank { PLACEHOLDER_FINGERPRINT_HEX },
                isTrusted = isTrusted,
                avatarEmoji = resolvedPeerAvatarEmoji(discovered.avatarEmoji),
                deviceName = resolvedPeerDeviceName(discovered.deviceName)
            )
        }
        storedPeersFlow.value = rustCore.listAllPeers()
    }

    fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String = ""
    ) {
        rustCore.addPeer(
            identifier = identifier,
            alias = alias,
            fingerprintHex = fingerprintHex,
            isTrusted = isTrusted,
            avatarEmoji = resolvedPeerAvatarEmoji(avatarEmoji),
            deviceName = resolvedPeerDeviceName(deviceName)
        )
        storedPeersFlow.value = rustCore.listAllPeers()
    }

    fun removePeer(identifier: String): Boolean {
        val removed = rustCore.removePeer(identifier)
        storedPeersFlow.value = rustCore.listAllPeers()
        return removed
    }

    private fun syncDiscoveredMetadataIntoStore(
        discovered: List<PeerBridgeModel>,
        stored: List<PeerBridgeModel>
    ) {
        if (discovered.isEmpty() || stored.isEmpty()) return
        val discoveredById = discovered.associateBy { it.identifier }
        var didUpdate = false
        stored.forEach { saved ->
            val livePeer = discoveredById[saved.identifier] ?: return@forEach
            val update = resolvedPeerMetadataUpdate(saved, livePeer) ?: return@forEach
            val persisted = runCatching {
                rustCore.addPeer(
                    identifier = saved.identifier,
                    alias = update.alias,
                    fingerprintHex = update.fingerprintHex,
                    isTrusted = saved.isTrusted,
                    avatarEmoji = update.avatarEmoji,
                    deviceName = update.deviceName
                )
            }.isSuccess
            if (persisted) didUpdate = true
        }
        if (didUpdate) {
            storedPeersFlow.value = loadStoredPeersSafely()
        }
    }

    private fun loadStoredPeersSafely(): List<PeerBridgeModel> =
        runCatching { rustCore.listAllPeers() }.getOrDefault(emptyList())
}
