package com.airship.features.trustlist

import androidx.annotation.StringRes
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import com.airship.features.auth.AuthSessionProvider
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.OwnAccountDeviceProviding
import com.airship.features.auth.PeerDirectoryEntry
import com.airship.features.auth.PeerDirectoryLookingUp
import com.airship.features.auth.TrustedContactRecord
import com.airship.features.auth.TrustedContactsResult
import com.airship.features.auth.TrustedContactsSyncCoordinator
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class SocialFilterTab(@param:StringRes val titleRes: Int) {
    All(R.string.airship_all),
    Trusted(R.string.airship_trusted),
    Nearby(R.string.airship_nearby)
}

private fun isMeaningfulPeerAlias(alias: String, peerId: String): Boolean {
    val trimmed = alias.trim()
    return trimmed.isNotEmpty() && !trimmed.equals(peerId, ignoreCase = true)
}

private fun resolvedDirectoryPeerAlias(
    entry: PeerDirectoryEntry,
    existingPeer: PeerBridgeModel?
): String {
    if (isMeaningfulPeerAlias(entry.displayAlias, entry.userNameId)) {
        return entry.displayAlias.trim()
    }
    if (existingPeer != null && isMeaningfulPeerAlias(existingPeer.displayAlias, entry.userNameId)) {
        return existingPeer.displayAlias
    }
    val trimmedDirectoryAlias = entry.displayAlias.trim()
    return trimmedDirectoryAlias.ifEmpty { entry.userNameId }
}

private fun resolvedUpdatedContactRecord(
    entry: PeerDirectoryEntry,
    existingPeer: PeerBridgeModel
): TrustedContactRecord? {
    val nextAlias = resolvedDirectoryPeerAlias(entry, existingPeer)
    val nextEmoji = resolvedPeerAvatarEmoji(entry.avatarEmoji)
    val nextDeviceName = entry.deviceName.ifBlank { existingPeer.deviceName }
    val nextFingerprint = entry.fingerprintHex.ifBlank { existingPeer.fingerprintHex }
    val hasChanged = nextAlias != existingPeer.displayAlias ||
        nextEmoji != existingPeer.avatarEmoji ||
        nextDeviceName != existingPeer.deviceName ||
        !nextFingerprint.equals(existingPeer.fingerprintHex, ignoreCase = true)
    if (!hasChanged) return null

    return TrustedContactRecord(
        peerIdentifier = existingPeer.identifier,
        displayAlias = nextAlias,
        deviceName = nextDeviceName,
        avatarEmoji = nextEmoji,
        fingerprintHex = nextFingerprint,
        isTrusted = existingPeer.isTrusted,
        linkedUid = entry.ownerUid.takeIf { it.isNotBlank() }
    )
}

sealed class TrustListConfirmationAction {
    data class AddUser(val identifier: String, val alias: String) : TrustListConfirmationAction()
    data class ToggleTrust(val peer: PeerBridgeModel) : TrustListConfirmationAction()

    val title: UiText
        get() = when (this) {
            is AddUser -> UiText.Resource(R.string.airship_add_user_to_trust_list)
            is ToggleTrust -> if (peer.isTrusted) {
                UiText.Resource(R.string.airship_remove_from_trust_list)
            } else {
                UiText.Resource(R.string.airship_add_to_trust_list)
            }
        }

    val message: UiText
        get() = when (this) {
            is AddUser -> UiText.Resource(R.string.airship_add_str_str_to_your_trust_list, alias, identifier)
            is ToggleTrust -> if (peer.isTrusted) {
                UiText.Resource(
                    R.string.airship_incoming_packages_from_str_str_will_require_manu,
                    peer.displayAlias,
                    peer.identifier
                )
            } else {
                UiText.Resource(
                    R.string.airship_incoming_packages_from_str_str_will_be_downloade,
                    peer.displayAlias,
                    peer.identifier
                )
            }
        }

    val confirmButtonTitle: UiText
        get() = when (this) {
            is AddUser -> UiText.Resource(R.string.airship_add_user)
            is ToggleTrust -> if (peer.isTrusted) {
                UiText.Resource(R.string.airship_remove_trust)
            } else {
                UiText.Resource(R.string.airship_trust)
            }
        }

    val isDestructive: Boolean
        get() = this is ToggleTrust && peer.isTrusted
}

data class TrustListUiState(
    val localSocialId: String = "",
    val isAuthenticated: Boolean = true,
    val peers: List<PeerBridgeModel> = emptyList(),
    val isRefreshingPeers: Boolean = false,
    val selectedFilter: SocialFilterTab = SocialFilterTab.All,
    val searchQuery: String = "",
    val isAddDrawerExpanded: Boolean = false,
    val newUserIdInput: String = "",
    val pendingConfirmation: TrustListConfirmationAction? = null,
    val errorMessage: UiText? = null
) {
    val filteredPeers: List<PeerBridgeModel>
        get() {
            val remotePeers = peers.filterNot { peer ->
                localSocialId.isNotBlank() && peer.identifier.equals(localSocialId, ignoreCase = true)
            }
            val byFilter = when (selectedFilter) {
                SocialFilterTab.All -> remotePeers
                SocialFilterTab.Trusted -> remotePeers.filter { it.isTrusted }
                SocialFilterTab.Nearby -> remotePeers.filter { it.isNearby }
            }
            val matchingQuery = if (searchQuery.isBlank()) {
                byFilter
            } else {
                byFilter.filter { peer ->
                    peer.displayAlias.contains(searchQuery, ignoreCase = true) ||
                        peer.identifier.contains(searchQuery, ignoreCase = true) ||
                        peer.deviceName.contains(searchQuery, ignoreCase = true)
                }
            }
            return matchingQuery.sortedBy { it.displayAlias.lowercase() }
        }
}

class TrustListViewModel(
    private val coreBridge: AirShipCoreBridge,
    private val authSessionProvider: AuthSessionProvider? = null,
    private val peerDirectoryLookup: PeerDirectoryLookingUp? = null,
    private val ownAccountDeviceProvider: OwnAccountDeviceProviding? = null,
    private val trustedContactsCoordinator: TrustedContactsSyncCoordinator? = null
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        TrustListUiState(
            localSocialId = coreBridge.getLocalUserNameId(),
            isAuthenticated = authSessionProvider?.currentSession?.isAuthenticated ?: true
        )
    )
    val uiState: StateFlow<TrustListUiState> = _uiState.asStateFlow()
    private val directoryRefreshedPeerIds = mutableSetOf<String>()

    init {
        observeAuthSession()
        observeOwnAccountDevices()
        observePeersReactively()
        loadPeers()
    }

    private fun observeAuthSession() {
        val provider = authSessionProvider ?: return
        viewModelScope.launch {
            provider.sessionFlow.collect { session ->
                if (!session.isAuthenticated) {
                    directoryRefreshedPeerIds.clear()
                }
                _uiState.update { current ->
                    current.copy(
                        isAuthenticated = session.isAuthenticated,
                        pendingConfirmation = if (session.isAuthenticated) current.pendingConfirmation else null,
                        isAddDrawerExpanded = if (session.isAuthenticated) current.isAddDrawerExpanded else false
                    )
                }
            }
        }
    }

    private fun observeOwnAccountDevices() {
        val provider = ownAccountDeviceProvider ?: return
        viewModelScope.launch {
            provider.ownAccountDeviceIds.collect { ownIds ->
                _uiState.update { current ->
                    current.copy(peers = tagOwnAccountDevices(current.peers, ownIds))
                }
            }
        }
    }

    private fun tagOwnAccountDevices(
        peers: List<PeerBridgeModel>,
        ownIds: Set<String> = ownAccountDeviceProvider?.ownAccountDeviceIds?.value.orEmpty()
    ): List<PeerBridgeModel> {
        if (ownIds.isEmpty()) return peers
        return peers.map { peer ->
            peer.copy(isOwnAccountDevice = peer.identifier in ownIds)
        }
    }

    private fun isSessionAuthenticated(): Boolean =
        authSessionProvider?.currentSession?.isAuthenticated ?: true

    private fun observePeersReactively() {
        viewModelScope.launch {
            coreBridge.observePeers().collect { latestPeers ->
                _uiState.update {
                    it.copy(
                        localSocialId = coreBridge.getLocalUserNameId(),
                        peers = tagOwnAccountDevices(latestPeers)
                    )
                }
            }
        }
    }

    fun loadPeers() {
        viewModelScope.launch {
            if (reloadLocalPeersSnapshot()) {
                refreshPendingSavedPeersFromDirectory()
            }
        }
    }

    fun refreshPeers() {
        viewModelScope.launch {
            val startedAtMillis = System.currentTimeMillis()
            directoryRefreshedPeerIds.clear()
            _uiState.update { it.copy(isRefreshingPeers = true, errorMessage = null) }
            coreBridge.refreshDiscovery()
            val elapsedMillis = System.currentTimeMillis() - startedAtMillis
            val remainingMillis = (1_000L - elapsedMillis).coerceAtLeast(0L)
            if (remainingMillis > 0L) delay(remainingMillis)
            if (reloadLocalPeersSnapshot()) {
                refreshPendingSavedPeersFromDirectory()
            }
            _uiState.update { it.copy(isRefreshingPeers = false) }
        }
    }

    private suspend fun reloadLocalPeersSnapshot(): Boolean {
        val latestSocialId = coreBridge.getLocalUserNameId()
        return when (val result = coreBridge.listPeers()) {
            is BridgeResult.Success -> {
                _uiState.update {
                    it.copy(
                        localSocialId = latestSocialId,
                        peers = tagOwnAccountDevices(result.value)
                    )
                }
                true
            }

            is BridgeResult.Failure -> {
                _uiState.update {
                    it.copy(localSocialId = latestSocialId, errorMessage = result.uiText)
                }
                false
            }
        }
    }

    private suspend fun refreshPendingSavedPeersFromDirectory() {
        val lookup = peerDirectoryLookup ?: return
        if (!isSessionAuthenticated()) return
        val pendingPeers = _uiState.value.peers.filter { peer ->
            (peer.isSaved || peer.isTrusted) &&
                !peer.isNearby &&
                peer.identifier !in directoryRefreshedPeerIds
        }
        if (pendingPeers.isEmpty()) return
        pendingPeers.forEach { directoryRefreshedPeerIds.add(it.identifier) }

        var didUpdateAny = false
        for (peer in pendingPeers) {
            if (refreshSavedPeerFromDirectory(peer, lookup)) {
                didUpdateAny = true
            }
        }
        if (didUpdateAny && isSessionAuthenticated()) {
            reloadLocalPeersSnapshot()
        }
    }

    private suspend fun refreshSavedPeerFromDirectory(
        peer: PeerBridgeModel,
        lookup: PeerDirectoryLookingUp
    ): Boolean {
        val entry = when (val result = lookup.lookupPeer(peer.identifier)) {
            is DeviceRegistryResult.Success -> result.value
            is DeviceRegistryResult.Failure -> null
        } ?: return false

        val updatedRecord = resolvedUpdatedContactRecord(entry, peer) ?: return false
        coreBridge.addPeer(
            identifier = peer.identifier,
            alias = updatedRecord.displayAlias,
            fingerprintHex = updatedRecord.fingerprintHex,
            isTrusted = peer.isTrusted,
            avatarEmoji = updatedRecord.avatarEmoji,
            deviceName = updatedRecord.deviceName
        )
        if (peer.isTrusted) {
            trustedContactsCoordinator?.syncUpsertContact(updatedRecord)
        }
        return true
    }

    fun selectFilter(filter: SocialFilterTab) {
        _uiState.update { it.copy(selectedFilter = filter) }
    }

    fun updateSearchQuery(query: String) {
        _uiState.value = _uiState.value.copy(searchQuery = query)
    }

    fun toggleAddDrawer() {
        _uiState.value = _uiState.value.copy(isAddDrawerExpanded = !_uiState.value.isAddDrawerExpanded)
    }

    fun updateNewUserId(input: String) {
        _uiState.value = _uiState.value.copy(newUserIdInput = input)
    }

    fun requestAddUserConfirmation() {
        if (!isSessionAuthenticated()) return
        val trimmedId = _uiState.value.newUserIdInput.trim()
        if (trimmedId.isEmpty()) return
        if (trimmedId.equals(coreBridge.getLocalUserNameId(), ignoreCase = true)) {
            _uiState.update {
                it.copy(errorMessage = UiText.Resource(R.string.airship_you_cannot_add_your_own_device_to_the_trust_list))
            }
            return
        }
        val matchingPeerAlias = _uiState.value.peers
            .firstOrNull { it.identifier.equals(trimmedId, ignoreCase = true) }
            ?.displayAlias
            ?.takeIf { it.isNotBlank() }
        val resolvedAlias = matchingPeerAlias ?: trimmedId
        _uiState.update {
            it.copy(pendingConfirmation = TrustListConfirmationAction.AddUser(trimmedId, resolvedAlias))
        }
    }

    fun requestToggleTrustConfirmation(peer: PeerBridgeModel) {
        if (!isSessionAuthenticated()) return
        _uiState.update {
            it.copy(pendingConfirmation = TrustListConfirmationAction.ToggleTrust(peer))
        }
    }

    fun cancelPendingConfirmation() {
        _uiState.update { it.copy(pendingConfirmation = null) }
    }

    fun confirmPendingAction() {
        if (!isSessionAuthenticated()) {
            cancelPendingConfirmation()
            return
        }
        val action = _uiState.value.pendingConfirmation ?: return
        _uiState.update { it.copy(pendingConfirmation = null) }
        when (action) {
            is TrustListConfirmationAction.AddUser -> submitNewUser()
            is TrustListConfirmationAction.ToggleTrust -> toggleTrust(action.peer)
        }
    }

    fun consumeError() {
        _uiState.update { it.copy(errorMessage = null) }
    }

    fun toggleTrust(peer: PeerBridgeModel) {
        if (!isSessionAuthenticated()) return
        viewModelScope.launch {
            val syncResult = if (peer.isTrusted) {
                coreBridge.removePeer(peer.identifier)
                trustedContactsCoordinator?.syncDeleteContact(peer.identifier)
            } else {
                coreBridge.setPeerTrust(peer.identifier, true)
                trustedContactsCoordinator?.syncUpsertContact(
                    TrustedContactRecord(
                        peerIdentifier = peer.identifier,
                        displayAlias = peer.displayAlias,
                        deviceName = peer.deviceName,
                        avatarEmoji = peer.avatarEmoji,
                        fingerprintHex = peer.fingerprintHex.ifBlank { "0".repeat(64) },
                        isTrusted = true
                    )
                )
            }
            if (syncResult is TrustedContactsResult.Failure) {
                _uiState.update { it.copy(errorMessage = syncResult.uiText) }
            }
            loadPeers()
        }
    }

    fun undoConfirmedAction(action: TrustListConfirmationAction) {
        if (!isSessionAuthenticated()) return
        when (action) {
            is TrustListConfirmationAction.ToggleTrust -> {
                val invertedPeer = action.peer.copy(isTrusted = !action.peer.isTrusted)
                toggleTrust(invertedPeer)
            }
            is TrustListConfirmationAction.AddUser -> {
                viewModelScope.launch {
                    coreBridge.removePeer(action.identifier)
                    val syncResult = trustedContactsCoordinator?.syncDeleteContact(action.identifier)
                    if (syncResult is TrustedContactsResult.Failure) {
                        _uiState.update { it.copy(errorMessage = syncResult.uiText) }
                    }
                    loadPeers()
                }
            }
        }
    }

    fun submitNewUser() {
        if (!isSessionAuthenticated()) return
        val trimmedId = _uiState.value.newUserIdInput.trim()
        if (trimmedId.isEmpty()) return
        if (trimmedId.equals(coreBridge.getLocalUserNameId(), ignoreCase = true)) {
            _uiState.update {
                it.copy(errorMessage = UiText.Resource(R.string.airship_you_cannot_add_your_own_device_to_the_trust_list))
            }
            return
        }

        viewModelScope.launch {
            val existingPeer = _uiState.value.peers.firstOrNull {
                it.identifier.equals(trimmedId, ignoreCase = true)
            }
            val directoryEntry = when (val lookupResult = peerDirectoryLookup?.lookupPeer(trimmedId)) {
                is DeviceRegistryResult.Success -> lookupResult.value
                is DeviceRegistryResult.Failure -> {
                    if (existingPeer == null) {
                        _uiState.update { it.copy(errorMessage = lookupResult.uiText) }
                        return@launch
                    }
                    null
                }
                null -> null
            }

            val contactRecord = when {
                directoryEntry != null -> addDirectoryPeer(directoryEntry, existingPeer)
                existingPeer != null -> addExistingPeer(existingPeer)
                else -> addPlaceholderPeer(trimmedId)
            }
            val syncResult = trustedContactsCoordinator?.syncUpsertContact(contactRecord)
            if (syncResult is TrustedContactsResult.Failure) {
                _uiState.update { it.copy(errorMessage = syncResult.uiText) }
            }
            _uiState.value = _uiState.value.copy(
                newUserIdInput = "",
                isAddDrawerExpanded = false
            )
            reloadLocalPeersSnapshot()
        }
    }

    private suspend fun addDirectoryPeer(
        entry: PeerDirectoryEntry,
        existingPeer: PeerBridgeModel?
    ): TrustedContactRecord {
        val resolvedAlias = resolvedDirectoryPeerAlias(entry, existingPeer)
        val resolvedDeviceName = entry.deviceName.ifBlank { existingPeer?.deviceName.orEmpty() }
        val resolvedEmoji = resolvedPeerAvatarEmoji(entry.avatarEmoji)
        val resolvedFingerprint = entry.fingerprintHex.takeIf { it.length == 64 }
            ?: existingPeer?.fingerprintHex?.takeIf { it.length == 64 }
            ?: "0".repeat(64)
        directoryRefreshedPeerIds.add(entry.userNameId)
        coreBridge.addPeer(
            identifier = entry.userNameId,
            alias = resolvedAlias,
            fingerprintHex = resolvedFingerprint,
            isTrusted = true,
            avatarEmoji = resolvedEmoji,
            deviceName = resolvedDeviceName
        )
        return TrustedContactRecord(
            peerIdentifier = entry.userNameId,
            displayAlias = resolvedAlias,
            deviceName = resolvedDeviceName,
            avatarEmoji = resolvedEmoji,
            fingerprintHex = resolvedFingerprint,
            isTrusted = true,
            linkedUid = entry.ownerUid.takeIf { it.isNotBlank() }
        )
    }

    private suspend fun addExistingPeer(existingPeer: PeerBridgeModel): TrustedContactRecord {
        val resolvedFingerprint = existingPeer.fingerprintHex.ifBlank { "0".repeat(64) }
        coreBridge.addPeer(
            identifier = existingPeer.identifier,
            alias = existingPeer.displayAlias,
            fingerprintHex = resolvedFingerprint,
            isTrusted = true,
            avatarEmoji = existingPeer.avatarEmoji,
            deviceName = existingPeer.deviceName
        )
        return TrustedContactRecord(
            peerIdentifier = existingPeer.identifier,
            displayAlias = existingPeer.displayAlias,
            deviceName = existingPeer.deviceName,
            avatarEmoji = existingPeer.avatarEmoji,
            fingerprintHex = resolvedFingerprint,
            isTrusted = true
        )
    }

    private suspend fun addPlaceholderPeer(identifier: String): TrustedContactRecord {
        val placeholderFingerprint = "0".repeat(64)
        coreBridge.addPeer(
            identifier = identifier,
            alias = identifier,
            fingerprintHex = placeholderFingerprint,
            isTrusted = true
        )
        return TrustedContactRecord(
            peerIdentifier = identifier,
            displayAlias = identifier,
            fingerprintHex = placeholderFingerprint,
            isTrusted = true
        )
    }
}
