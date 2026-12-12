package com.airship.features.receive

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.TextSnippet
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.DownloadForOffline
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Smartphone
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressPhase
import com.airship.corebridge.TransferProgressUpdate
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AirShipSnackbarHost
import com.airship.designsystem.AirShipSnackbarTone
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.PeerRadarView
import com.airship.designsystem.SegmentedToggle
import com.airship.designsystem.TransferModeOption
import com.airship.designsystem.airShipGlassSurface
import com.airship.designsystem.localizeRawErrorText
import com.airship.designsystem.showAirShipSnackbar
import com.skdvcsm.airship.R
import kotlinx.coroutines.launch

// -----------------------------------------------------------------------------
// 1. Metrics & Pure Clipboard Helper
// -----------------------------------------------------------------------------

private object ReceiveScreenMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 20.dp
    val PackageSpacing = 14.dp
    val PackageListPadding = 16.dp
    val RowSpacing = 12.dp
    val RowVerticalPadding = 8.dp
    val DownloadIconSize = 24.dp
    val DownloadedIconSize = 22.dp
    val PrimaryButtonVerticalPadding = 14.dp
    val DownloadingSpacing = 18.dp
    val CompletedIconSize = 56.dp
    val PreviewSheetMaxTextHeight = 320.dp
}

private fun copyTextToAndroidClipboard(context: Context, label: String, textContent: String) {
    val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText(label, textContent))
}

// -----------------------------------------------------------------------------
// 2. Waiting State & Copy / Text Preview Components
// -----------------------------------------------------------------------------

@Composable
private fun RefreshPeersPillButton(
    isRefreshing: Boolean,
    onRefresh: () -> Unit
) {
    FilledTonalButton(
        onClick = onRefresh,
        enabled = !isRefreshing,
        shape = CircleShape,
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = AirShipColors.SecondaryCardBackground,
            contentColor = AirShipColors.AccentCyan
        )
    ) {
        if (isRefreshing) {
            CircularProgressIndicator(
                color = AirShipColors.AccentCyan,
                strokeWidth = 2.dp,
                modifier = Modifier.size(16.dp)
            )
        } else {
            Icon(
                imageVector = Icons.Rounded.Refresh,
                contentDescription = stringResource(R.string.airship_refresh),
                modifier = Modifier.size(18.dp)
            )
        }
        Spacer(modifier = Modifier.size(8.dp))
        Text(
            text = if (isRefreshing) stringResource(R.string.airship_searching) else stringResource(R.string.airship_refresh),
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun CopyTextPillButton(
    isCopied: Boolean,
    onCopy: () -> Unit
) {
    val hapticFeedback = LocalHapticFeedback.current
    FilledTonalButton(
        onClick = {
            hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
            onCopy()
        },
        shape = CircleShape,
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = AirShipColors.SelectionHighlight,
            contentColor = if (isCopied) AirShipColors.StatusGreen else AirShipColors.AccentCyan
        )
    ) {
        Icon(
            imageVector = if (isCopied) Icons.Rounded.Check else Icons.Rounded.ContentCopy,
            contentDescription = if (isCopied) stringResource(R.string.airship_copied) else stringResource(R.string.airship_copy),
            modifier = Modifier.size(15.dp)
        )
        Spacer(modifier = Modifier.size(5.dp))
        Text(
            text = if (isCopied) stringResource(R.string.airship_copied) else stringResource(R.string.airship_copy),
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ReceivedTextPreviewSheet(
    item: ReceivedItem,
    isCopied: Boolean,
    onCopy: () -> Unit,
    onDismiss: () -> Unit
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val textContent = item.textContent.orEmpty()

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = AirShipColors.PrimaryBackground,
        dragHandle = {
            BottomSheetDefaults.DragHandle(color = AirShipColors.TextSecondary.copy(alpha = 0.4f))
        }
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.TextSnippet,
                    contentDescription = item.name,
                    tint = AirShipColors.AccentCyan
                )
                Text(
                    text = item.name,
                    color = AirShipColors.TextPrimary,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 96.dp, max = ReceiveScreenMetrics.PreviewSheetMaxTextHeight)
                    .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                    .padding(14.dp)
                    .verticalScroll(rememberScrollState())
            ) {
                SelectionContainer {
                    Text(
                        text = textContent,
                        color = AirShipColors.TextPrimary,
                        fontSize = 15.sp,
                        lineHeight = 22.sp
                    )
                }
            }
            Button(
                onClick = onCopy,
                modifier = Modifier.fillMaxWidth(),
                shape = CircleShape,
                contentPadding = PaddingValues(vertical = 13.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = AirShipColors.AccentCyan,
                    contentColor = AirShipColors.OnAccentForeground
                )
            ) {
                Icon(
                    imageVector = if (isCopied) Icons.Rounded.Check else Icons.Rounded.ContentCopy,
                    contentDescription = null,
                    modifier = Modifier.size(18.dp)
                )
                Spacer(modifier = Modifier.size(8.dp))
                Text(
                    text = if (isCopied) {
                        stringResource(R.string.airship_copied_to_clipboard)
                    } else {
                        stringResource(R.string.airship_copy_text)
                    },
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun LocalDeviceIdentityPill(deviceName: String) {
    Surface(
        shape = CircleShape,
        color = AirShipColors.SecondaryCardBackground,
        tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Rounded.Smartphone,
                contentDescription = stringResource(R.string.airship_your_device_3),
                tint = AirShipColors.AccentCyan,
                modifier = Modifier.size(16.dp)
            )
            Text(
                text = stringResource(R.string.airship_your_device),
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium
            )
            Text(
                text = deviceName,
                color = AirShipColors.TextPrimary,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
private fun WaitingState(
    localDeviceName: String,
    nearbyPeers: List<PeerBridgeModel>,
    isRefreshing: Boolean,
    onRefreshPeers: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)
    ) {
        PeerRadarView(nearbyPeers = nearbyPeers)
        if (nearbyPeers.isEmpty()) {
            Text(
                text = stringResource(R.string.airship_no_nearby_users_found),
                color = AirShipColors.TextPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold
            )
            Text(
                text = stringResource(R.string.airship_make_sure_devices_are_on_the_same_wi_fi_network),
                color = AirShipColors.TextSecondary,
                fontSize = 13.sp,
                textAlign = TextAlign.Center
            )
        } else {
            Text(
                text = stringResource(R.string.airship_waiting_for_your_package),
                color = AirShipColors.TextPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.Medium
            )
        }
        RefreshPeersPillButton(isRefreshing = isRefreshing, onRefresh = onRefreshPeers)
        if (localDeviceName.isNotBlank()) {
            LocalDeviceIdentityPill(deviceName = localDeviceName)
        }
    }
}

// -----------------------------------------------------------------------------
// 3. Package Received, Downloading & Completed States
// -----------------------------------------------------------------------------

@Composable
private fun ReceivedPackageRow(
    item: ReceivedItem,
    isCopied: Boolean,
    onDownloadItem: (String) -> Unit,
    onPreviewText: (ReceivedItem) -> Unit,
    onCopyText: (ReceivedItem) -> Unit
) {
    val canPreviewText = item.isTextSnippet && !item.textContent.isNullOrEmpty()
    val rowModifier = if (canPreviewText) Modifier.clickable { onPreviewText(item) } else Modifier
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(rowModifier)
            .padding(vertical = ReceiveScreenMetrics.RowVerticalPadding),
        horizontalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.RowSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = if (item.isTextSnippet) Icons.AutoMirrored.Rounded.TextSnippet else Icons.Rounded.Description,
            contentDescription = item.name,
            tint = AirShipColors.AccentCyan
        )
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(text = item.name, color = AirShipColors.TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            val subtitle = item.textContent ?: "${item.byteSize / 1024} KB"
            Text(
                text = subtitle,
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (item.isDownloaded && canPreviewText) {
            CopyTextPillButton(isCopied = isCopied, onCopy = { onCopyText(item) })
        } else {
            IconButton(onClick = { onDownloadItem(item.identifier) }) {
                val iconVector = if (item.isDownloaded) Icons.Rounded.CheckCircle else Icons.Rounded.DownloadForOffline
                val iconTint = if (item.isDownloaded) AirShipColors.StatusGreen else AirShipColors.AccentCyan
                val iconSize = if (item.isDownloaded) ReceiveScreenMetrics.DownloadedIconSize else ReceiveScreenMetrics.DownloadIconSize
                Icon(imageVector = iconVector, contentDescription = stringResource(R.string.airship_download), tint = iconTint, modifier = Modifier.size(iconSize))
            }
        }
    }
}

@Composable
private fun PackageReceivedState(
    senderAlias: String?,
    items: List<ReceivedItem>,
    copiedItemId: String?,
    onDownloadItem: (String) -> Unit,
    onPreviewText: (ReceivedItem) -> Unit,
    onCopyText: (ReceivedItem) -> Unit,
    onDownloadAll: () -> Unit,
    onDecline: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.PackageSpacing)
    ) {
        Text(text = stringResource(R.string.airship_package_received), color = AirShipColors.TextPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        if (senderAlias != null) {
            Text(text = stringResource(R.string.airship_from_str, senderAlias), color = AirShipColors.AccentCyan, fontSize = 14.sp)
        }
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                .padding(ReceiveScreenMetrics.PackageListPadding)
        ) {
            items(items, key = { it.identifier }) { item ->
                ReceivedPackageRow(
                    item = item,
                    isCopied = copiedItemId == item.identifier,
                    onDownloadItem = onDownloadItem,
                    onPreviewText = onPreviewText,
                    onCopyText = onCopyText
                )
            }
        }
        val hapticFeedback = LocalHapticFeedback.current
        Button(
            onClick = {
                hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                onDownloadAll()
            },
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(vertical = ReceiveScreenMetrics.PrimaryButtonVerticalPadding),
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.OnAccentForeground
            ),
            shape = CircleShape
        ) {
            Text(text = stringResource(R.string.airship_download_all), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
        OutlinedButton(
            onClick = onDecline,
            modifier = Modifier.fillMaxWidth(),
            shape = CircleShape,
            border = BorderStroke(1.dp, AirShipColors.TextSecondary.copy(alpha = 0.35f)),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = AirShipColors.TextSecondary)
        ) {
            Text(text = stringResource(R.string.airship_decline), fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun DownloadingState(
    downloadProgress: TransferProgressUpdate?,
    modifier: Modifier = Modifier
) {
    val transferringFraction = if (downloadProgress?.phase is TransferProgressPhase.Transferring) {
        downloadProgress.fractionCompleted
    } else {
        null
    }
    val statusText = if (transferringFraction != null) {
        val percent = (transferringFraction * 100f).toInt().coerceIn(0, 100)
        stringResource(R.string.airship_downloading_package_num, percent)
    } else {
        stringResource(R.string.airship_downloading_package)
    }
    Column(
        modifier = modifier.fillMaxWidth().padding(horizontal = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.DownloadingSpacing, Alignment.CenterVertically)
    ) {
        if (transferringFraction != null) {
            LinearProgressIndicator(
                progress = { transferringFraction },
                color = AirShipColors.AccentCyan,
                trackColor = AirShipColors.SecondaryCardBackground,
                drawStopIndicator = {},
                modifier = Modifier.fillMaxWidth(0.75f)
            )
        } else {
            CircularProgressIndicator(color = AirShipColors.AccentCyan)
        }
        Text(
            text = statusText,
            color = AirShipColors.AccentCyan,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun SavedItemRow(
    item: ReceivedItem,
    isCopied: Boolean,
    onPreviewText: (ReceivedItem) -> Unit,
    onCopyText: (ReceivedItem) -> Unit
) {
    val hasTextPreview = item.isTextSnippet && !item.textContent.isNullOrEmpty()
    val rowModifier = if (hasTextPreview) Modifier.clickable { onPreviewText(item) } else Modifier
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(rowModifier)
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = if (item.isTextSnippet) Icons.AutoMirrored.Rounded.TextSnippet else Icons.Rounded.Description,
            contentDescription = item.name,
            tint = AirShipColors.StatusGreen
        )
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = item.name,
                color = AirShipColors.TextPrimary,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            val subtitle = item.textContent ?: item.savedFilePath ?: "${item.byteSize / 1024} KB"
            Text(
                text = subtitle,
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (hasTextPreview) {
            CopyTextPillButton(isCopied = isCopied, onCopy = { onCopyText(item) })
        } else {
            Icon(
                imageVector = Icons.Rounded.CheckCircle,
                contentDescription = stringResource(R.string.airship_saved),
                tint = AirShipColors.StatusGreen,
                modifier = Modifier.size(ReceiveScreenMetrics.DownloadedIconSize)
            )
        }
    }
}

@Composable
private fun CompletedState(
    senderAlias: String?,
    savedItems: List<ReceivedItem>,
    copiedItemId: String?,
    onPreviewText: (ReceivedItem) -> Unit,
    onCopyText: (ReceivedItem) -> Unit,
    onDone: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.PackageSpacing)
    ) {
        Icon(
            imageVector = Icons.Rounded.CheckCircle,
            contentDescription = stringResource(R.string.airship_done),
            tint = AirShipColors.StatusGreen,
            modifier = Modifier.size(ReceiveScreenMetrics.CompletedIconSize)
        )
        Text(text = stringResource(R.string.airship_all_items_saved), color = AirShipColors.TextPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        if (!senderAlias.isNullOrBlank()) {
            Text(
                text = stringResource(R.string.airship_from_str, senderAlias),
                color = AirShipColors.AccentCyan,
                fontSize = 14.sp
            )
        }
        Text(
            text = stringResource(R.string.airship_saved_to_downloads_airship),
            color = AirShipColors.TextSecondary,
            fontSize = 12.sp
        )
        if (savedItems.isNotEmpty()) {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                    .padding(ReceiveScreenMetrics.PackageListPadding)
            ) {
                items(savedItems, key = { it.identifier }) { item ->
                    SavedItemRow(
                        item = item,
                        isCopied = copiedItemId == item.identifier,
                        onPreviewText = onPreviewText,
                        onCopyText = onCopyText
                    )
                }
            }
        }
        Button(
            onClick = onDone,
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(vertical = ReceiveScreenMetrics.PrimaryButtonVerticalPadding),
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.OnAccentForeground
            ),
            shape = CircleShape
        ) {
            Text(text = stringResource(R.string.airship_done), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

// -----------------------------------------------------------------------------
// 4. Sender Cancellation Dialog & Root Receive Screen
// -----------------------------------------------------------------------------

@Composable
private fun SenderCancellationDialog(
    message: String,
    onDismiss: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(28.dp),
        containerColor = AirShipColors.SecondaryCardBackground,
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = Icons.Rounded.Cancel,
                    contentDescription = null,
                    tint = AirShipColors.DestructiveRed,
                    modifier = Modifier.size(26.dp)
                )
                Text(
                    text = stringResource(R.string.airship_transfer_cancelled),
                    color = AirShipColors.TextPrimary,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        text = {
            Text(
                text = localizeRawErrorText(message).asString(),
                color = AirShipColors.TextSecondary
            )
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text(text = stringResource(R.string.airship_ok), color = AirShipColors.AccentCyan, fontWeight = FontWeight.SemiBold)
            }
        }
    )
}

@Composable
fun ReceiveScreen(
    viewModel: ReceiveViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    selectedMode: TransferModeOption = TransferModeOption.Receive,
    onSelectMode: (TransferModeOption) -> Unit = viewModel::updateSelectedMode,
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()
    val context = LocalContext.current
    val snackbarHostState = remember { SnackbarHostState() }
    val coroutineScope = rememberCoroutineScope()
    var copiedItemId by remember { mutableStateOf<String?>(null) }
    var previewingTextItem by remember { mutableStateOf<ReceivedItem?>(null) }

    val handleCopyText: (ReceivedItem) -> Unit = { item ->
        val text = item.textContent
        if (!text.isNullOrEmpty()) {
            copyTextToAndroidClipboard(context, item.name, text)
            copiedItemId = item.identifier
            coroutineScope.launch {
                snackbarHostState.showAirShipSnackbar(
                    message = context.getString(R.string.airship_copied_to_clipboard_2),
                    tone = AirShipSnackbarTone.Success,
                    duration = SnackbarDuration.Short
                )
            }
        }
    }

    LaunchedEffect(Unit) {
        viewModel.refreshLocalIdentity()
        viewModel.startObserving()
    }

    LaunchedEffect(uiState.errorMessage) {
        val error = uiState.errorMessage ?: return@LaunchedEffect
        snackbarHostState.showAirShipSnackbar(
            message = error,
            tone = AirShipSnackbarTone.Error,
            actionLabel = context.getString(R.string.airship_ok),
            duration = SnackbarDuration.Short
        )
    }

    val cancellationAlert = uiState.cancellationAlertMessage
    if (cancellationAlert != null) {
        SenderCancellationDialog(
            message = cancellationAlert,
            onDismiss = viewModel::dismissCancellationAlert
        )
    }

    val activePreviewItem = previewingTextItem
    if (activePreviewItem != null) {
        ReceivedTextPreviewSheet(
            item = activePreviewItem,
            isCopied = copiedItemId == activePreviewItem.identifier,
            onCopy = { handleCopyText(activePreviewItem) },
            onDismiss = { previewingTextItem = null }
        )
    }

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(ReceiveScreenMetrics.ScreenPadding),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.SectionSpacing)
        ) {
            SegmentedToggle(
                selectedOption = selectedMode,
                onOptionSelected = onSelectMode
            )
            when (val status = uiState.screenStatus) {
                is ReceiveScreenStatus.Waiting -> WaitingState(
                    localDeviceName = uiState.localDisplayAlias,
                    nearbyPeers = uiState.nearbyPeers,
                    isRefreshing = uiState.isRefreshingPeers,
                    onRefreshPeers = viewModel::refreshNearbyPeers,
                    modifier = Modifier.weight(1f)
                )
                is ReceiveScreenStatus.PackageReceived -> PackageReceivedState(
                    senderAlias = uiState.senderAlias,
                    items = status.items,
                    copiedItemId = copiedItemId,
                    onDownloadItem = viewModel::downloadSingleItem,
                    onPreviewText = { previewingTextItem = it },
                    onCopyText = handleCopyText,
                    onDownloadAll = viewModel::downloadAllItems,
                    onDecline = viewModel::declineIncomingPackage,
                    modifier = Modifier.weight(1f)
                )
                is ReceiveScreenStatus.Downloading -> DownloadingState(
                    downloadProgress = uiState.downloadProgress,
                    modifier = Modifier.weight(1f)
                )
                is ReceiveScreenStatus.Completed -> CompletedState(
                    senderAlias = uiState.senderAlias,
                    savedItems = uiState.savedItems,
                    copiedItemId = copiedItemId,
                    onPreviewText = { previewingTextItem = it },
                    onCopyText = handleCopyText,
                    onDone = {
                        copiedItemId = null
                        previewingTextItem = null
                        viewModel.resetToWaiting()
                    },
                    modifier = Modifier.weight(1f)
                )
            }
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
        AirShipSnackbarHost(
            hostState = snackbarHostState,
            modifier = Modifier.align(Alignment.BottomCenter)
        )
    }
}
