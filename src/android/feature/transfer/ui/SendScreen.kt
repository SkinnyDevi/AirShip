package com.airship.features.send

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AppNavigationTab
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.SegmentedToggle
import com.airship.designsystem.TransferModeOption
import com.skdvcsm.airship.R

private object SendScreenMetrics {
    val HorizontalPadding = 16.dp
    val TopPadding = 16.dp
    val BottomPadding = 16.dp
    val SectionSpacing = 20.dp
    val HeaderFontSize = 22.sp
    const val SendButtonTransitionScale = 0.92f
    const val DefaultTargetPeerId = "NEARBY_PEER"
}

private data class SendAttachmentActions(
    val onPickPhotos: () -> Unit,
    val onCaptureCamera: () -> Unit,
    val onPickFiles: () -> Unit,
    val onAddText: () -> Unit
)

@Composable
private fun rememberSendAttachmentActions(
    viewModel: SendViewModel,
    onOpenTextEditor: () -> Unit
): SendAttachmentActions {
    val launchPhotoPicker = rememberDocumentPickerAction(
        mimeFilter = SendDocumentDefaults.PhotoMimeFilter,
        fallbackNameRes = SendDocumentDefaults.FallbackPhotoNameRes,
        fallbackMimeType = SendDocumentDefaults.FallbackPhotoMimeType
    ) { metadata, documentUri ->
        viewModel.addPhoto(metadata.displayName, metadata.byteSize, metadata.mimeType, documentUri.toString())
    }
    val launchFilePicker = rememberDocumentPickerAction(
        mimeFilter = SendDocumentDefaults.DocumentMimeFilter,
        fallbackNameRes = SendDocumentDefaults.FallbackFileNameRes,
        fallbackMimeType = SendDocumentDefaults.FallbackFileMimeType
    ) { metadata, documentUri ->
        viewModel.addFile(metadata.displayName, metadata.byteSize, metadata.mimeType, documentUri.toString())
    }
    val onPickPhotos = rememberMediaPermissionGatedAction(launchPhotoPicker)
    val onPickFiles = rememberMediaPermissionGatedAction(launchFilePicker)
    val onCaptureCamera = rememberPermissionGatedCameraAction { name, byteSize, contentUri ->
        viewModel.addCameraCapture(name, byteSize, contentUri)
    }

    return SendAttachmentActions(
        onPickPhotos = onPickPhotos,
        onCaptureCamera = onCaptureCamera,
        onPickFiles = onPickFiles,
        onAddText = onOpenTextEditor
    )
}

@Composable
private fun SendScreenContent(
    uiState: SendUiState,
    activeTab: AppNavigationTab,
    actions: SendAttachmentActions,
    onModeSelected: (TransferModeOption) -> Unit,
    onRemoveItem: (String) -> Unit,
    onSendPackage: () -> Unit,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val hasStagedItems = uiState.stagedItems.isNotEmpty()
    val canSendPackage = hasStagedItems && uiState.transferStatus != SendTransferStatus.Sending

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryDarkBackground)) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(
                    start = SendScreenMetrics.HorizontalPadding,
                    top = SendScreenMetrics.TopPadding,
                    end = SendScreenMetrics.HorizontalPadding,
                    bottom = SendScreenMetrics.BottomPadding
                ),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(SendScreenMetrics.SectionSpacing)
        ) {
            SegmentedToggle(selectedOption = uiState.selectedMode, onOptionSelected = onModeSelected)
            Text(
                text = stringResource(R.string.airship_create_your_package),
                color = AirShipColors.TextPrimary,
                fontSize = SendScreenMetrics.HeaderFontSize,
                fontWeight = FontWeight.Bold
            )
            AttachmentActionRow(
                onPickPhotos = actions.onPickPhotos,
                onCaptureCamera = actions.onCaptureCamera,
                onPickFiles = actions.onPickFiles,
                onAddText = actions.onAddText
            )
            StagingContainer(
                items = uiState.stagedItems,
                onRemoveItem = onRemoveItem,
                modifier = Modifier.weight(1f)
            )
            AnimatedVisibility(
                visible = hasStagedItems,
                enter = fadeIn() + slideInVertically { it / 2 } + scaleIn(initialScale = SendScreenMetrics.SendButtonTransitionScale),
                exit = fadeOut() + slideOutVertically { it / 2 } + scaleOut(targetScale = SendScreenMetrics.SendButtonTransitionScale)
            ) {
                SendPackageActionButton(
                    itemCount = uiState.stagedItems.size,
                    enabled = canSendPackage,
                    onSendPackage = onSendPackage
                )
            }
            FloatingBottomBar(
                currentTab = activeTab,
                onTabSelected = onTabSelected
            )
        }
    }
}

@Composable
fun SendScreen(
    viewModel: SendViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    selectedMode: TransferModeOption = TransferModeOption.Send,
    onSelectMode: (TransferModeOption) -> Unit = viewModel::updateSelectedMode,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val uiState by viewModel.uiState.collectAsState()
    var isTextSheetVisible by remember { mutableStateOf(false) }
    var isPeerSelectorVisible by remember { mutableStateOf(false) }
    val attachmentActions = rememberSendAttachmentActions(
        viewModel = viewModel,
        onOpenTextEditor = { isTextSheetVisible = true }
    )

    LaunchedEffect(Unit) {
        viewModel.startObservingPeers()
    }

    AnimatedContent(
        targetState = isPeerSelectorVisible,
        transitionSpec = {
            if (targetState) {
                (slideInHorizontally { it } + fadeIn())
                    .togetherWith(slideOutHorizontally { -it / 4 } + fadeOut())
            } else {
                (slideInHorizontally { -it / 4 } + fadeIn())
                    .togetherWith(slideOutHorizontally { it } + fadeOut())
            }
        },
        label = "sendToSelectRecipientNav"
    ) { showingRecipientSelector ->
        if (showingRecipientSelector) {
            SelectRecipientScreen(
                stagedItems = uiState.stagedItems,
                nearbyPeers = uiState.nearbyPeers,
                transferStatus = uiState.transferStatus,
                transferProgress = uiState.transferProgress,
                isRefreshingPeers = uiState.isRefreshingPeers,
                onRefreshPeers = viewModel::refreshNearbyPeers,
                onSelectPeer = viewModel::dispatchPackage,
                onCancelTransfer = viewModel::cancelActiveTransfer,
                onDismissError = viewModel::dismissTransferError,
                onCompleteDone = {
                    viewModel.finishCompletedTransfer()
                    isPeerSelectorVisible = false
                },
                onSendAgain = viewModel::sendAgain,
                onBack = {
                    if (uiState.transferStatus == SendTransferStatus.Sending) {
                        viewModel.cancelActiveTransfer()
                    } else {
                        viewModel.dismissTransferError()
                    }
                    isPeerSelectorVisible = false
                },
                modifier = modifier
            )
        } else {
            SendScreenContent(
                uiState = uiState.copy(selectedMode = selectedMode),
                activeTab = activeTab,
                actions = attachmentActions,
                onModeSelected = onSelectMode,
                onRemoveItem = viewModel::removeItem,
                onSendPackage = {
                    if (uiState.nearbyPeers.isEmpty()) viewModel.refreshNearbyPeers()
                    isPeerSelectorVisible = true
                },
                onTabSelected = onTabSelected,
                modifier = modifier
            )
        }
    }

    if (isTextSheetVisible) {
        SendTextAttachmentSheet(
            onDismiss = { isTextSheetVisible = false },
            onSubmitText = { submittedText ->
                viewModel.addTextSnippet(
                    snippet = submittedText,
                    defaultItemName = context.getString(R.string.airship_pasted_text)
                )
                isTextSheetVisible = false
            }
        )
    }
}
