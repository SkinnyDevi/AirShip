package com.airship.features.receive

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferCancellationConstants
import com.airship.designsystem.TransferModeOption
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

data class ReceivedItem(
    val identifier: String,
    val name: String,
    val byteSize: Long,
    val isTextSnippet: Boolean = false,
    val textContent: String? = null,
    val savedFilePath: String? = null,
    val isDownloaded: Boolean = false
)

sealed class ReceiveScreenStatus {
    data object Waiting : ReceiveScreenStatus()
    data class PackageReceived(val items: List<ReceivedItem>) : ReceiveScreenStatus()
    data object Downloading : ReceiveScreenStatus()
    data object Completed : ReceiveScreenStatus()
}

data class ReceiveUiState(
    val screenStatus: ReceiveScreenStatus = ReceiveScreenStatus.Waiting,
    val selectedMode: TransferModeOption = TransferModeOption.Receive,
    val localUserNameId: String = "",
    val localDisplayAlias: String = "",
    val nearbyPeers: List<PeerBridgeModel> = emptyList(),
    val isRefreshingPeers: Boolean = false,
    val activePackageId: String? = null,
    val senderAlias: String? = null,
    val savedItems: List<ReceivedItem> = emptyList(),
    val errorMessage: String? = null,
    val cancellationAlertMessage: String? = null
)

class ReceiveViewModel(
    private val coreBridge: AirShipCoreBridge
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        ReceiveUiState(
            localUserNameId = coreBridge.getLocalUserNameId(),
            localDisplayAlias = coreBridge.getLocalDisplayAlias()
        )
    )
    val uiState: StateFlow<ReceiveUiState> = _uiState.asStateFlow()

    private var isObserving = false

    fun startObserving() {
        if (isObserving) return
        isObserving = true
        viewModelScope.launch {
            coreBridge.observePeers().collect { discoveredPeers ->
                _uiState.update { it.copy(nearbyPeers = discoveredPeers.filter { peer -> peer.isNearby }) }
            }
        }
        viewModelScope.launch {
            coreBridge.observeIncomingPackageEvents().collect { incomingEvent ->
                handleIncomingPackageEvent(incomingEvent)
            }
        }
    }

    fun refreshLocalIdentity() {
        _uiState.update {
            it.copy(
                localUserNameId = coreBridge.getLocalUserNameId(),
                localDisplayAlias = coreBridge.getLocalDisplayAlias()
            )
        }
    }

    fun refreshNearbyPeers() {
        viewModelScope.launch {
            val startedAtMillis = System.currentTimeMillis()
            _uiState.update { it.copy(isRefreshingPeers = true) }
            coreBridge.refreshDiscovery()
            val elapsedMillis = System.currentTimeMillis() - startedAtMillis
            val remainingMillis = (1_000L - elapsedMillis).coerceAtLeast(0L)
            if (remainingMillis > 0L) delay(remainingMillis)
            val peers = when (val result = coreBridge.listPeers()) {
                is BridgeResult.Success -> result.value.filter { peer -> peer.isNearby }
                is BridgeResult.Failure -> _uiState.value.nearbyPeers
            }
            _uiState.update { it.copy(nearbyPeers = peers, isRefreshingPeers = false) }
        }
    }

    fun updateSelectedMode(mode: TransferModeOption) {
        _uiState.update { it.copy(selectedMode = mode) }
    }

    fun simulateIncomingPackage(items: List<ReceivedItem>) {
        _uiState.update { it.copy(screenStatus = ReceiveScreenStatus.PackageReceived(items)) }
    }

    fun downloadSingleItem(identifier: String) {
        val currentStatus = _uiState.value.screenStatus
        if (currentStatus !is ReceiveScreenStatus.PackageReceived) return
        val activePackageId = _uiState.value.activePackageId
        if (activePackageId == null) {
            markItemDownloadedLocally(currentStatus.items, identifier)
            return
        }
        downloadViaBridge(activePackageId, listOf(identifier))
    }

    fun downloadAllItems() {
        val currentStatus = _uiState.value.screenStatus
        if (currentStatus !is ReceiveScreenStatus.PackageReceived) return
        val activePackageId = _uiState.value.activePackageId
        if (activePackageId == null) {
            _uiState.update { it.copy(screenStatus = ReceiveScreenStatus.Completed) }
            return
        }
        downloadViaBridge(activePackageId, currentStatus.items.map { it.identifier })
    }

    fun declineIncomingPackage() {
        val activePackageId = _uiState.value.activePackageId
        viewModelScope.launch {
            if (activePackageId != null) {
                coreBridge.declineIncomingPackage(activePackageId)
            }
            resetToWaiting()
        }
    }

    fun resetToWaiting() {
        _uiState.update {
            it.copy(
                screenStatus = ReceiveScreenStatus.Waiting,
                activePackageId = null,
                senderAlias = null,
                savedItems = emptyList(),
                errorMessage = null
            )
        }
    }

    fun dismissCancellationAlert() {
        _uiState.update { it.copy(cancellationAlertMessage = null) }
    }

    private fun handleIncomingPackageEvent(event: IncomingPackageEvent) {
        when (event) {
            is IncomingPackageEvent.OfferReceived -> handleIncomingOffer(event.offer)
            is IncomingPackageEvent.CancelledBySender -> handleSenderCancellation(event.packageId)
        }
    }

    private fun handleSenderCancellation(packageId: String) {
        val currentState = _uiState.value
        if (currentState.activePackageId != packageId) return
        if (currentState.screenStatus is ReceiveScreenStatus.Completed) return
        _uiState.update {
            it.copy(
                screenStatus = ReceiveScreenStatus.Waiting,
                activePackageId = null,
                senderAlias = null,
                savedItems = emptyList(),
                errorMessage = null,
                cancellationAlertMessage = TransferCancellationConstants.ReceiverCancelledBySenderAlert
            )
        }
    }

    private fun handleIncomingOffer(offer: IncomingPackageBridgeModel) {
        val mappedItems = offer.items.map { item ->
            ReceivedItem(
                identifier = item.identifier,
                name = item.name,
                byteSize = item.byteSize,
                isTextSnippet = item.isTextSnippet,
                textContent = item.textContent
            )
        }
        _uiState.update {
            it.copy(
                screenStatus = ReceiveScreenStatus.PackageReceived(mappedItems),
                activePackageId = offer.packageId,
                senderAlias = offer.senderAlias,
                errorMessage = null,
                cancellationAlertMessage = null
            )
        }
    }

    private fun markItemDownloadedLocally(items: List<ReceivedItem>, identifier: String) {
        val updatedItems = items.map { item ->
            if (item.identifier == identifier) item.copy(isDownloaded = true) else item
        }
        _uiState.update { it.copy(screenStatus = ReceiveScreenStatus.PackageReceived(updatedItems)) }
    }

    private fun downloadViaBridge(packageId: String, itemIds: List<String>) {
        viewModelScope.launch {
            _uiState.update { it.copy(screenStatus = ReceiveScreenStatus.Downloading, errorMessage = null) }
            when (val result = coreBridge.acceptIncomingPackage(packageId, itemIds)) {
                is BridgeResult.Success -> {
                    val saved = result.value.map { item ->
                        ReceivedItem(
                            identifier = item.identifier,
                            name = item.name,
                            byteSize = item.byteSize,
                            isTextSnippet = item.isTextSnippet,
                            textContent = item.textContent,
                            savedFilePath = item.savedFilePath,
                            isDownloaded = true
                        )
                    }
                    _uiState.update {
                        it.copy(
                            screenStatus = ReceiveScreenStatus.Completed,
                            savedItems = saved,
                            activePackageId = null
                        )
                    }
                }

                is BridgeResult.Failure -> {
                    _uiState.update {
                        it.copy(
                            screenStatus = ReceiveScreenStatus.Waiting,
                            activePackageId = null,
                            errorMessage = result.message
                        )
                    }
                }
            }
        }
    }
}
