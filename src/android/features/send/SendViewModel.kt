package com.airship.features.send

import androidx.lifecycle.ViewModel
import com.airship.corebridge.AirShipCoreBridge
import com.airship.designsystem.TransferModeOption
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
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
    val contentUri: String? = null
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
    val selectedMode: TransferModeOption = TransferModeOption.Send
)

private fun createStagedItem(
    name: String,
    byteSize: Long,
    mimeType: String,
    typeLabel: String,
    contentUri: String? = null
): StagedItem = StagedItem(
    identifier = UUID.randomUUID().toString(),
    name = name,
    byteSize = byteSize.coerceAtLeast(0L),
    mimeType = mimeType,
    typeLabel = typeLabel,
    contentUri = contentUri
)

class SendViewModel(
    private val coreBridge: AirShipCoreBridge
) : ViewModel() {

    private val _uiState = MutableStateFlow(SendUiState())
    val uiState: StateFlow<SendUiState> = _uiState.asStateFlow()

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
        val byteSize = snippet.toByteArray().size.toLong()
        val item = createStagedItem(
            name = StagedAttachmentDefaults.DefaultTextItemName,
            byteSize = byteSize,
            mimeType = StagedAttachmentDefaults.PlainTextMimeType,
            typeLabel = StagedAttachmentDefaults.TextTypeLabel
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
        if (_uiState.value.stagedItems.isEmpty()) return
        _uiState.update { it.copy(transferStatus = SendTransferStatus.Sending) }
        // Simulate transfer execution via bridge
        _uiState.update { it.copy(transferStatus = SendTransferStatus.Completed) }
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
