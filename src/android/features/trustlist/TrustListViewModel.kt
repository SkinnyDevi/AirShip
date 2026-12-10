package com.airship.features.trustlist

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.PeerBridgeModel
import com.airship.features.auth.AuthSessionProvider
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.OwnAccountDeviceProviding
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

enum class SocialFilterTab(val title: String) {
    All("All"),
    Trusted("Trusted"),
    Nearby("Nearby")
}

sealed class TrustListConfirmationAction {
    data class AddUser(val identifier: String, val alias: String) : TrustListConfirmationAction()
    data class ToggleTrust(val peer: PeerBridgeModel) : TrustListConfirmationAction()

    val title: String
        get() = when (this) {
            is AddUser -> "Add User to Trust List"
            is ToggleTrust -> if (peer.isTrusted) "Remove from Trust List?" else "Add to Trust List?"
        }

    val message: String
        get() = when (this) {
            is AddUser -> "Add $alias ($identifier) to your trust list?"
            is ToggleTrust -> if (peer.isTrusted) {
                "Incoming packages from ${peer.displayAlias} (${peer.identifier}) will require manual approval."
            } else {
                "Incoming packages from ${peer.displayAlias} (${peer.identifier}) will be downloaded automatically."
            }
        }

    val confirmButtonTitle: String
        get() = when (this) {
            is AddUser -> "Add User"
            is ToggleTrust -> if (peer.isTrusted) "Remove Trust" else "Trust"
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
    val errorMessage: String? = null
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
            val latestSocialId = coreBridge.getLocalUserNameId()
            when (val result = coreBridge.listPeers()) {
                is BridgeResult.Success -> _uiState.update {
                    it.copy(localSocialId = latestSocialId, peers = tagOwnAccountDevices(result.value))
                }

                is BridgeResult.Failure -> _uiState.update {
                    it.copy(localSocialId = latestSocialId, errorMessage = result.message)
                }
            }
        }
    }

    fun refreshPeers() {
        viewModelScope.launch {
            val startedAtMillis = System.currentTimeMillis()
            _uiState.update { it.copy(isRefreshingPeers = true, errorMessage = null) }
            coreBridge.refreshDiscovery()
            val elapsedMillis = System.currentTimeMillis() - startedAtMillis
            val remainingMillis = (1_000L - elapsedMillis).coerceAtLeast(0L)
            if (remainingMillis > 0L) delay(remainingMillis)
            val latestSocialId = coreBridge.getLocalUserNameId()
            val refreshedPeers = when (val result = coreBridge.listPeers()) {
                is BridgeResult.Success -> result.value
                is BridgeResult.Failure -> _uiState.value.peers
            }
            _uiState.update {
                it.copy(
                    localSocialId = latestSocialId,
                    peers = refreshedPeers,
                    isRefreshingPeers = false
                )
            }
        }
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
            _uiState.update { it.copy(errorMessage = "You cannot add your own device to the trust list.") }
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
                _uiState.update { it.copy(errorMessage = syncResult.message) }
            }
            loadPeers()
        }
    }

    fun submitNewUser() {
        if (!isSessionAuthenticated()) return
        val trimmedId = _uiState.value.newUserIdInput.trim()
        if (trimmedId.isEmpty()) return
        if (trimmedId.equals(coreBridge.getLocalUserNameId(), ignoreCase = true)) {
            _uiState.update { it.copy(errorMessage = "You cannot add your own device to the trust list.") }
            return
        }

        viewModelScope.launch {
            val directoryEntry = lookupPeerDirectoryEntry(trimmedId)
            val resolvedAlias = directoryEntry?.displayAlias?.takeIf { it.isNotBlank() } ?: trimmedId
            val resolvedFingerprint = directoryEntry?.fingerprintHex?.takeIf { it.length == 64 }
                ?: "0".repeat(64)
            val resolvedDeviceName = directoryEntry?.deviceName.orEmpty()

            coreBridge.addPeer(
                identifier = trimmedId,
                alias = resolvedAlias,
                fingerprintHex = resolvedFingerprint,
                isTrusted = true,
                deviceName = resolvedDeviceName
            )
            val syncResult = trustedContactsCoordinator?.syncUpsertContact(
                TrustedContactRecord(
                    peerIdentifier = trimmedId,
                    displayAlias = resolvedAlias,
                    deviceName = resolvedDeviceName,
                    fingerprintHex = resolvedFingerprint,
                    isTrusted = true,
                    linkedUid = directoryEntry?.ownerUid
                )
            )
            if (syncResult is TrustedContactsResult.Failure) {
                _uiState.update { it.copy(errorMessage = syncResult.message) }
            }
            _uiState.value = _uiState.value.copy(
                newUserIdInput = "",
                isAddDrawerExpanded = false
            )
            loadPeers()
        }
    }

    private suspend fun lookupPeerDirectoryEntry(userNameId: String) =
        when (val result = peerDirectoryLookup?.lookupPeer(userNameId)) {
            is DeviceRegistryResult.Success -> result.value
            else -> null
        }
}
