package com.airship.features.auth

import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.PeerBridgeModel
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

private val PLACEHOLDER_FINGERPRINT_HEX = "0".repeat(64)

private fun peerMatchesRemoteContact(
    localPeer: PeerBridgeModel,
    remote: TrustedContactRecord
): Boolean = localPeer.displayAlias == remote.displayAlias &&
    localPeer.deviceName == remote.deviceName &&
    localPeer.avatarEmoji == remote.avatarEmoji &&
    localPeer.fingerprintHex.equals(remote.fingerprintHex, ignoreCase = true) &&
    localPeer.isTrusted == remote.isTrusted

class TrustedContactsSyncCoordinator(
    private val coreBridge: AirShipCoreBridge,
    private val authSessionProvider: AuthSessionProvider,
    private val trustedContactsStore: TrustedContactsSyncing,
    private val onContactsReconciled: () -> Unit = {}
) {
    private var sessionCollectorJob: Job? = null
    private var remoteContactsJob: Job? = null
    private var activeSyncedUid: String? = null

    fun startObserving(scope: CoroutineScope) {
        if (sessionCollectorJob != null) return
        sessionCollectorJob = scope.launch {
            authSessionProvider.sessionFlow.collect { session ->
                when (session) {
                    is AuthSessionState.SignedIn -> attachRemoteListener(scope, session.account.uid)
                    AuthSessionState.SignedOut -> detachRemoteListenerAndRevokeLocal()
                }
            }
        }
    }

    fun stopObserving() {
        remoteContactsJob?.cancel()
        remoteContactsJob = null
        sessionCollectorJob?.cancel()
        sessionCollectorJob = null
        activeSyncedUid = null
    }

    suspend fun syncUpsertContact(contact: TrustedContactRecord): TrustedContactsResult<Unit> {
        val uid = authSessionProvider.currentSession.currentAccount?.uid
            ?: return TrustedContactsResult.Failure(
                message = "Not authenticated",
                uiText = UiText.Resource(R.string.airship_not_authenticated)
            )
        return trustedContactsStore.upsertTrustedContact(uid, contact.normalized())
    }

    suspend fun syncDeleteContact(peerIdentifier: String): TrustedContactsResult<Unit> {
        val uid = authSessionProvider.currentSession.currentAccount?.uid
            ?: return TrustedContactsResult.Failure(
                message = "Not authenticated",
                uiText = UiText.Resource(R.string.airship_not_authenticated)
            )
        return trustedContactsStore.deleteTrustedContact(uid, peerIdentifier)
    }

    suspend fun deleteAllContactsForAccount(uid: String): TrustedContactsResult<Unit> {
        remoteContactsJob?.cancel()
        remoteContactsJob = null
        activeSyncedUid = null
        val result = trustedContactsStore.deleteAllTrustedContacts(uid)
        revokeLocalSavedPeers()
        return result
    }

    suspend fun revokeLocalSavedPeers() {
        val currentPeers = (coreBridge.listPeers() as? BridgeResult.Success)?.value.orEmpty()
        var didChange = false
        currentPeers.filter { it.isSaved || it.isTrusted }.forEach { peer ->
            coreBridge.removePeer(peer.identifier)
            didChange = true
        }
        if (didChange) onContactsReconciled()
    }

    private suspend fun attachRemoteListener(scope: CoroutineScope, uid: String) {
        if (activeSyncedUid == uid && remoteContactsJob?.isActive == true) return
        remoteContactsJob?.cancel()
        activeSyncedUid = uid
        revokeLocalSavedPeers()
        remoteContactsJob = scope.launch {
            trustedContactsStore.observeTrustedContacts(uid).collect { remoteContacts ->
                reconcileRemoteContacts(remoteContacts)
            }
        }
    }

    private suspend fun detachRemoteListenerAndRevokeLocal() {
        remoteContactsJob?.cancel()
        remoteContactsJob = null
        activeSyncedUid = null
        revokeLocalSavedPeers()
    }

    private suspend fun reconcileRemoteContacts(remoteContacts: List<TrustedContactRecord>) {
        val localDeviceId = coreBridge.getLocalUserNameId()
        val localPeers = (coreBridge.listPeers() as? BridgeResult.Success)?.value.orEmpty()
        val remoteById = remoteContacts
            .map { it.normalized() }
            .filterNot { it.peerIdentifier.equals(localDeviceId, ignoreCase = true) }
            .associateBy { it.peerIdentifier }

        val addedOrUpdated = upsertMissingRemoteContacts(remoteById, localPeers.associateBy { it.identifier })
        val removed = removeStaleLocalPeers(localPeers, remoteById.keys)
        if (addedOrUpdated || removed) onContactsReconciled()
    }

    private suspend fun upsertMissingRemoteContacts(
        remoteById: Map<String, TrustedContactRecord>,
        localById: Map<String, PeerBridgeModel>
    ): Boolean {
        var didChange = false
        remoteById.values.forEach { remote ->
            val existing = localById[remote.peerIdentifier]
            if (existing != null && existing.isSaved && peerMatchesRemoteContact(existing, remote)) {
                return@forEach
            }
            coreBridge.addPeer(
                identifier = remote.peerIdentifier,
                alias = remote.displayAlias,
                fingerprintHex = remote.fingerprintHex.ifBlank { PLACEHOLDER_FINGERPRINT_HEX },
                isTrusted = remote.isTrusted,
                avatarEmoji = remote.avatarEmoji,
                deviceName = remote.deviceName
            )
            didChange = true
        }
        return didChange
    }

    private suspend fun removeStaleLocalPeers(
        localPeers: List<PeerBridgeModel>,
        activeRemoteIds: Set<String>
    ): Boolean {
        val stalePeers = localPeers.filter { (it.isSaved || it.isTrusted) && it.identifier !in activeRemoteIds }
        stalePeers.forEach { stale -> coreBridge.removePeer(stale.identifier) }
        return stalePeers.isNotEmpty()
    }
}
