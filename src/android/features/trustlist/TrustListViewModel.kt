package com.airship.features.trustlist

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.PeerBridgeModel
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
    val peers: List<PeerBridgeModel> = emptyList(),
    val isRefreshingPeers: Boolean = false,
    val selectedFilter: SocialFilterTab = SocialFilterTab.All,
    val searchQuery: String = "",
    val isAddDrawerExpanded: Boolean = false,
    val newUserIdInput: String = "",
    val newUserAliasInput: String = "",
    val pendingConfirmation: TrustListConfirmationAction? = null,
    val errorMessage: String? = null
) {
    val filteredPeers: List<PeerBridgeModel>
        get() {
            val byFilter = when (selectedFilter) {
                SocialFilterTab.All -> peers
                SocialFilterTab.Trusted -> peers.filter { it.isTrusted }
                SocialFilterTab.Nearby -> peers.filter { it.isNearby }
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
    private val coreBridge: AirShipCoreBridge
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        TrustListUiState(localSocialId = coreBridge.getLocalUserNameId())
    )
    val uiState: StateFlow<TrustListUiState> = _uiState.asStateFlow()

    init {
        observePeersReactively()
        loadPeers()
    }

    private fun observePeersReactively() {
        viewModelScope.launch {
            coreBridge.observePeers().collect { latestPeers ->
                _uiState.update {
                    it.copy(
                        localSocialId = coreBridge.getLocalUserNameId(),
                        peers = latestPeers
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
                    it.copy(localSocialId = latestSocialId, peers = result.value)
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

    fun updateNewUserAlias(input: String) {
        _uiState.value = _uiState.value.copy(newUserAliasInput = input)
    }

    fun requestAddUserConfirmation() {
        val trimmedId = _uiState.value.newUserIdInput.trim()
        if (trimmedId.isEmpty()) return
        val trimmedAlias = _uiState.value.newUserAliasInput.trim()
        val resolvedAlias = trimmedAlias.ifEmpty { trimmedId }
        _uiState.update {
            it.copy(pendingConfirmation = TrustListConfirmationAction.AddUser(trimmedId, resolvedAlias))
        }
    }

    fun requestToggleTrustConfirmation(peer: PeerBridgeModel) {
        _uiState.update {
            it.copy(pendingConfirmation = TrustListConfirmationAction.ToggleTrust(peer))
        }
    }

    fun cancelPendingConfirmation() {
        _uiState.update { it.copy(pendingConfirmation = null) }
    }

    fun confirmPendingAction() {
        val action = _uiState.value.pendingConfirmation ?: return
        _uiState.update { it.copy(pendingConfirmation = null) }
        when (action) {
            is TrustListConfirmationAction.AddUser -> submitNewUser()
            is TrustListConfirmationAction.ToggleTrust -> toggleTrust(action.peer)
        }
    }

    fun toggleTrust(peer: PeerBridgeModel) {
        viewModelScope.launch {
            if (peer.isTrusted) {
                coreBridge.removePeer(peer.identifier)
            } else {
                coreBridge.setPeerTrust(peer.identifier, true)
            }
            loadPeers()
        }
    }

    fun submitNewUser() {
        val trimmedId = _uiState.value.newUserIdInput.trim()
        val trimmedAlias = _uiState.value.newUserAliasInput.trim()
        if (trimmedId.isEmpty()) return

        val alias = if (trimmedAlias.isEmpty()) trimmedId else trimmedAlias
        val dummyFingerprint = "0".repeat(64)

        viewModelScope.launch {
            coreBridge.addPeer(trimmedId, alias, dummyFingerprint, true)
            _uiState.value = _uiState.value.copy(
                newUserIdInput = "",
                newUserAliasInput = "",
                isAddDrawerExpanded = false
            )
            loadPeers()
        }
    }
}
