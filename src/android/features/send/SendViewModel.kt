package com.airship.features.send

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.BridgeResult
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.platform.NoOpTransferConfirmationAlert
import com.airship.corebridge.platform.TransferConfirmationAlerting
import com.airship.designsystem.AirShipLocalization
import com.airship.designsystem.TransferModeOption
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import java.util.UUID

private object StagedAttachmentDefaults {
    const val DefaultImageMimeType = "image/jpeg"
    const val PlainTextMimeType = "text/plain"
    const val PhotoTypeLabel = "Photo"
    const val CameraTypeLabel = "Camera"
    const val FileTypeLabel = "File"
    const val TextTypeLabel = "Text"
    const val DefaultTextItemName = "Pasted Text"
}

data class StagedItem(
    val identifier: String,
    val name: String,
    val byteSize: Long,
    val mimeType: String,
    val typeLabel: String,
    val contentUri: String? = null,
    val textContent: String? = null
)

sealed class SendTransferStatus {
    data object Empty : SendTransferStatus()
    data object Staged : SendTransferStatus()
    data object Sending : SendTransferStatus()
    data object Completed : SendTransferStatus()
    data class Error(val message: String) : SendTransferStatus()
}

data class SendUiState(
    val stagedItems: List<StagedItem> = emptyList(),
    val transferStatus: SendTransferStatus = SendTransferStatus.Empty,
    val transferProgress: TransferProgressUpdate? = null,
    val selectedMode: TransferModeOption = TransferModeOption.Send,
    val nearbyPeers: List<PeerBridgeModel> = emptyList(),
    val isRefreshingPeers: Boolean = false
)

private fun createStagedItem(
    name: String,
    byteSize: Long,
    mimeType: String,
    typeLabel: String,
    contentUri: String? = null,
    textContent: String? = null
): StagedItem = StagedItem(
    identifier = UUID.randomUUID().toString(),
    name = name,
    byteSize = byteSize.coerceAtLeast(0L),
    mimeType = mimeType,
    typeLabel = typeLabel,
    contentUri = contentUri,
    textContent = textContent
)

private fun StagedItem.toOutgoingBridgeModel(): OutgoingAttachmentBridgeModel =
    OutgoingAttachmentBridgeModel(
        identifier = identifier,
        name = name,
        byteSize = byteSize,
        mimeType = mimeType,
        contentUri = contentUri,
        textContent = textContent
    )

class SendViewModel(
    private val coreBridge: AirShipCoreBridge,
    private val transferConfirmationAlert: TransferConfirmationAlerting = NoOpTransferConfirmationAlert
) : ViewModel() {

    private val _uiState = MutableStateFlow(SendUiState())
    val uiState: StateFlow<SendUiState> = _uiState.asStateFlow()

    private var isObservingPeers = false
    private var isCancellingActiveTransfer = false

    fun startObservingPeers() {
        if (isObservingPeers) return
        isObservingPeers = true
        viewModelScope.launch {
            coreBridge.observePeers().collect { peers ->
                _uiState.update { it.copy(nearbyPeers = peers.filter { peer -> peer.isNearby }) }
            }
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

    fun addPhoto(
        name: String,
        byteSize: Long,
        mimeType: String = StagedAttachmentDefaults.DefaultImageMimeType,
        contentUri: String? = null
    ) {
        val item = createStagedItem(name, byteSize, mimeType, StagedAttachmentDefaults.PhotoTypeLabel, contentUri)
        appendStagedItem(item)
    }

    fun addCameraCapture(
        name: String,
        byteSize: Long,
        contentUri: String? = null
    ) {
        val item = createStagedItem(
            name = name,
            byteSize = byteSize,
            mimeType = StagedAttachmentDefaults.DefaultImageMimeType,
            typeLabel = StagedAttachmentDefaults.CameraTypeLabel,
            contentUri = contentUri
        )
        appendStagedItem(item)
    }

    fun addFile(
        name: String,
        byteSize: Long,
        mimeType: String,
        contentUri: String? = null
    ) {
        val item = createStagedItem(name, byteSize, mimeType, StagedAttachmentDefaults.FileTypeLabel, contentUri)
        appendStagedItem(item)
    }

    fun addTextSnippet(snippet: String) {
        val byteSize = snippet.toByteArray(Charsets.UTF_8).size.toLong()
        val item = createStagedItem(
            name = AirShipLocalization.string(StagedAttachmentDefaults.DefaultTextItemName),
            byteSize = byteSize,
            mimeType = StagedAttachmentDefaults.PlainTextMimeType,
            typeLabel = StagedAttachmentDefaults.TextTypeLabel,
            textContent = snippet
        )
        appendStagedItem(item)
    }

    fun removeItem(identifier: String) {
        _uiState.update { currentState ->
            val updatedItems = currentState.stagedItems.filterNot { it.identifier == identifier }
            val nextStatus = if (updatedItems.isEmpty()) SendTransferStatus.Empty else SendTransferStatus.Staged
            currentState.copy(stagedItems = updatedItems, transferStatus = nextStatus)
        }
    }

    fun dispatchPackage(targetPeerId: String) {
        val itemsToSend = _uiState.value.stagedItems
        if (itemsToSend.isEmpty()) return
        isCancellingActiveTransfer = false
        _uiState.update { it.copy(transferStatus = SendTransferStatus.Sending, transferProgress = null) }

        viewModelScope.launch {
            val payloadModels = itemsToSend.map { it.toOutgoingBridgeModel() }
            val result = coreBridge.sendPackage(targetPeerId, payloadModels) { progressUpdate ->
                _uiState.update { it.copy(transferProgress = progressUpdate) }
            }
            if (isCancellingActiveTransfer) {
                isCancellingActiveTransfer = false
                return@launch
            }
            val nextStatus = when (result) {
                is BridgeResult.Success -> SendTransferStatus.Completed
                is BridgeResult.Failure -> SendTransferStatus.Error(result.message)
            }
            _uiState.update { it.copy(transferStatus = nextStatus) }
            if (nextStatus is SendTransferStatus.Completed) {
                transferConfirmationAlert.notifyTransferConfirmed()
            }
        }
    }

    fun cancelTransfer() = cancelActiveTransfer()

    fun cancelActiveTransfer() {
        isCancellingActiveTransfer = true
        viewModelScope.launch {
            coreBridge.cancelOutgoingTransfer()
            _uiState.update { currentState ->
                val nextStatus = if (currentState.stagedItems.isEmpty()) SendTransferStatus.Empty else SendTransferStatus.Staged
                currentState.copy(transferStatus = nextStatus, transferProgress = null)
            }
        }
    }

    fun finishCompletedTransfer() {
        _uiState.update {
            it.copy(
                stagedItems = emptyList(),
                transferStatus = SendTransferStatus.Empty,
                transferProgress = null
            )
        }
    }

    fun sendAgain() {
        isCancellingActiveTransfer = false
        _uiState.update { currentState ->
            val nextStatus =
                if (currentState.stagedItems.isEmpty()) SendTransferStatus.Empty else SendTransferStatus.Staged
            currentState.copy(
                transferStatus = nextStatus,
                transferProgress = null
            )
        }
    }

    fun dismissTransferError() {
        _uiState.update { currentState ->
            val nextStatus =
                if (currentState.stagedItems.isEmpty()) SendTransferStatus.Empty else SendTransferStatus.Staged
            currentState.copy(transferStatus = nextStatus, transferProgress = null)
        }
    }

    fun updateSelectedMode(mode: TransferModeOption) {
        _uiState.update { it.copy(selectedMode = mode) }
    }

    private fun appendStagedItem(item: StagedItem) {
        _uiState.update { currentState ->
            currentState.copy(
                stagedItems = currentState.stagedItems + item,
                transferStatus = SendTransferStatus.Staged
            )
        }
    }
}
