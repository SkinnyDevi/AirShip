package com.airship.features.receive

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferCancellationConstants
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.platform.IncomingPackageAlerting
import com.airship.corebridge.platform.NoOpIncomingPackageAlert
import com.airship.corebridge.platform.NoOpTransferConfirmationAlert
import com.airship.corebridge.platform.TransferConfirmationAlerting
import com.airship.corebridge.rustcore.RustAirShipCoreFacade
import com.airship.designsystem.TransferModeOption
import com.airship.domain.model.IncomingPackageDecision
import com.airship.domain.usecase.EvaluateIncomingPackageUseCase
import com.airship.features.auth.AuthSessionProvider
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
    val downloadProgress: TransferProgressUpdate? = null,
    val errorMessage: String? = null,
    val cancellationAlertMessage: String? = null
)

private fun isPeerMatchingOffer(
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
    val offerSenderId = offer.senderIdentifier.trim()
    if (offerSenderId.isEmpty()) return false
    return peer.identifier.equals(offerSenderId, ignoreCase = true)
}

private fun isTrustedSender(
    offer: IncomingPackageBridgeModel,
    peers: List<PeerBridgeModel>
): Boolean = peers.any { peer -> isPeerMatchingOffer(peer, offer) }

class ReceiveViewModel(
    private val coreBridge: AirShipCoreBridge,
    private val incomingPackageAlert: IncomingPackageAlerting = NoOpIncomingPackageAlert,
    private val transferConfirmationAlert: TransferConfirmationAlerting = NoOpTransferConfirmationAlert,
    private val authSessionProvider: AuthSessionProvider? = null,
    private val evaluateIncomingPackageUseCase: EvaluateIncomingPackageUseCase =
        EvaluateIncomingPackageUseCase(
            authSessionProvider = authSessionProvider,
            peerDirectoryPort = RustAirShipCoreFacade(coreBridge)
        )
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
            coreBridge.observeLocalIdentity().collect { identity ->
                _uiState.update {
                    it.copy(
                        localUserNameId = identity.userNameId,
                        localDisplayAlias = identity.displayAlias
                    )
                }
            }
        }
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
        incomingPackageAlert.notifyIncomingPackage()
    }

    fun downloadSingleItem(identifier: String) {
        val currentStatus = _uiState.value.screenStatus
        if (currentStatus !is ReceiveScreenStatus.PackageReceived) return
        val activePackageId = _uiState.value.activePackageId
        if (activePackageId == null) {
            markItemDownloadedLocally(currentStatus.items, identifier)
            return
        }
        downloadViaBridge(activePackageId, currentStatus.items, listOf(identifier))
    }

    fun downloadAllItems() {
        val currentStatus = _uiState.value.screenStatus
        if (currentStatus !is ReceiveScreenStatus.PackageReceived) return
        val activePackageId = _uiState.value.activePackageId
        if (activePackageId == null) {
            _uiState.update { it.copy(screenStatus = ReceiveScreenStatus.Completed) }
            transferConfirmationAlert.notifyTransferConfirmed()
            return
        }
        val remainingIds = currentStatus.items.filterNot { it.isDownloaded }.map { it.identifier }
        if (remainingIds.isEmpty()) {
            finishActivePackageAndComplete(activePackageId, currentStatus.items)
            return
        }
        downloadViaBridge(activePackageId, currentStatus.items, remainingIds)
    }

    fun declineIncomingPackage() {
        val activePackageId = _uiState.value.activePackageId
        viewModelScope.launch {
            if (activePackageId != null) {
                coreBridge.rejectIncomingPackage(activePackageId, "Declined by user")
            }
            clearPackageState()
        }
    }

    fun resetToWaiting() {
        val activePackageId = _uiState.value.activePackageId
        if (activePackageId != null) {
            viewModelScope.launch { coreBridge.finishIncomingPackage(activePackageId) }
        }
        clearPackageState()
    }

    private fun clearPackageState() {
        _uiState.update {
            it.copy(
                screenStatus = ReceiveScreenStatus.Waiting,
                activePackageId = null,
                senderAlias = null,
                savedItems = emptyList(),
                downloadProgress = null,
                errorMessage = null
            )
        }
    }

    fun dismissCancellationAlert() {
        _uiState.update { it.copy(cancellationAlertMessage = null) }
    }

    private suspend fun handleIncomingPackageEvent(event: IncomingPackageEvent) {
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

    private suspend fun handleIncomingOffer(offer: IncomingPackageBridgeModel) {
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
        incomingPackageAlert.notifyIncomingPackage()
        autoDownloadIfEligible(offer)
    }

    private suspend fun autoDownloadIfEligible(offer: IncomingPackageBridgeModel) {
        val decision = evaluateIncomingPackageUseCase.evaluate(
            offer = offer,
            fallbackPeers = _uiState.value.nearbyPeers
        )
        if (decision != IncomingPackageDecision.AutoDownload) return
        if (_uiState.value.activePackageId != offer.packageId) return
        downloadAllItems()
    }

    private fun markItemDownloadedLocally(items: List<ReceivedItem>, identifier: String) {
        val updatedItems = items.map { item ->
            if (item.identifier == identifier) item.copy(isDownloaded = true) else item
        }
        _uiState.update { it.copy(screenStatus = ReceiveScreenStatus.PackageReceived(updatedItems)) }
    }

    private fun downloadViaBridge(
        packageId: String,
        currentItems: List<ReceivedItem>,
        itemIds: List<String>
    ) {
        viewModelScope.launch {
            _uiState.update {
                it.copy(
                    screenStatus = ReceiveScreenStatus.Downloading,
                    downloadProgress = null,
                    errorMessage = null
                )
            }
            val result = coreBridge.downloadIncomingItems(packageId, itemIds) { progressUpdate ->
                _uiState.update { it.copy(downloadProgress = progressUpdate) }
            }
            when (result) {
                is BridgeResult.Success -> applyDownloadedBatch(packageId, currentItems, result.value)
                is BridgeResult.Failure -> _uiState.update {
                    it.copy(
                        screenStatus = ReceiveScreenStatus.Waiting,
                        activePackageId = null,
                        downloadProgress = null,
                        errorMessage = result.message
                    )
                }
            }
        }
    }

    private fun applyDownloadedBatch(
        packageId: String,
        currentItems: List<ReceivedItem>,
        downloadedModels: List<IncomingItemBridgeModel>
    ) {
        val downloadedById = downloadedModels.associateBy { it.identifier }
        val updatedItems = currentItems.map { existing ->
            val downloaded = downloadedById[existing.identifier] ?: return@map existing
            existing.copy(
                byteSize = downloaded.byteSize,
                isTextSnippet = downloaded.isTextSnippet,
                textContent = downloaded.textContent ?: existing.textContent,
                savedFilePath = downloaded.savedFilePath ?: existing.savedFilePath,
                isDownloaded = true
            )
        }
        val allDownloaded = updatedItems.all { it.isDownloaded }
        if (allDownloaded) {
            finishActivePackageAndComplete(packageId, updatedItems)
            return
        }
        _uiState.update {
            it.copy(
                screenStatus = ReceiveScreenStatus.PackageReceived(updatedItems),
                savedItems = updatedItems.filter { item -> item.isDownloaded },
                downloadProgress = null
            )
        }
    }

    private fun finishActivePackageAndComplete(
        packageId: String,
        completedItems: List<ReceivedItem>
    ) {
        viewModelScope.launch { coreBridge.finishIncomingPackage(packageId) }
        _uiState.update {
            it.copy(
                screenStatus = ReceiveScreenStatus.Completed,
                savedItems = completedItems,
                activePackageId = null,
                downloadProgress = null
            )
        }
        transferConfirmationAlert.notifyTransferConfirmed()
    }
}
