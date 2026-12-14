package com.airship.features.send

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.Inventory2
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Radar
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressPhase
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.formattedPeerSubtitle
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.BlimpLogo
import com.airship.designsystem.PeerEmojiAvatar
import com.airship.designsystem.PeerRadarView
import com.airship.designsystem.UiText
import com.airship.designsystem.airShipGlassSurface
import com.airship.designsystem.localizeRawErrorText
import com.airship.designsystem.radarPeerDisplayLabel
import com.skdvcsm.airship.R

// -----------------------------------------------------------------------------
// 1. Display Mode Enum & Formatting Helpers
// -----------------------------------------------------------------------------

enum class PeerSelectorDisplayMode {
    Radar,
    List
}

internal fun formatReadyToSendSummary(itemCount: Int): UiText =
    if (itemCount == 1) {
        UiText.Resource(R.string.airship_ready_to_send_1_item)
    } else {
        UiText.Resource(R.string.airship_ready_to_send_num_items, itemCount)
    }

// -----------------------------------------------------------------------------
// 2. Top Navigation Bar & Package Summary Card
// -----------------------------------------------------------------------------

@Composable
private fun SelectRecipientTopBar(
    isRefreshing: Boolean,
    onBack: () -> Unit,
    onRefreshPeers: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        IconButton(onClick = onBack) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                contentDescription = stringResource(R.string.airship_back),
                tint = AirShipColors.TextPrimary
            )
        }
        Text(
            text = stringResource(R.string.airship_select_recipient),
            color = AirShipColors.TextPrimary,
            fontSize = 19.sp,
            fontWeight = FontWeight.Bold
        )
        IconButton(onClick = onRefreshPeers, enabled = !isRefreshing) {
            if (isRefreshing) {
                CircularProgressIndicator(
                    color = AirShipColors.AccentCyan,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(18.dp)
                )
            } else {
                Icon(
                    imageVector = Icons.Rounded.Refresh,
                    contentDescription = stringResource(R.string.airship_refresh_peers),
                    tint = AirShipColors.AccentCyan
                )
            }
        }
    }
}

@Composable
private fun PackageSummaryCard(
    itemCount: Int,
    totalByteSize: Long
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius), shadowElevation = 6.dp)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Rounded.Inventory2,
            contentDescription = stringResource(R.string.airship_package),
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(26.dp)
        )
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = formatReadyToSendSummary(itemCount).asString(),
                color = AirShipColors.TextPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold
            )
            Text(
                text = formatStagedByteSize(totalByteSize),
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp
            )
        }
    }
}

// -----------------------------------------------------------------------------
// 3. Mode Toggle Buttons & Empty / Scanning States
// -----------------------------------------------------------------------------

@Composable
private fun ShowListModeButton(onClick: () -> Unit) {
    FilledTonalButton(
        onClick = onClick,
        shape = CircleShape,
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = AirShipColors.SecondaryCardBackground,
            contentColor = AirShipColors.AccentCyan
        )
    ) {
        Icon(
            imageVector = Icons.Rounded.MoreHoriz,
            contentDescription = stringResource(R.string.airship_show_nearby_users_in_a_list),
            modifier = Modifier.size(20.dp)
        )
    }
}

@Composable
private fun ShowRadarModeButton(onClick: () -> Unit) {
    FilledTonalButton(
        onClick = onClick,
        shape = CircleShape,
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = AirShipColors.SecondaryCardBackground,
            contentColor = AirShipColors.AccentCyan
        )
    ) {
        Icon(
            imageVector = Icons.Rounded.Radar,
            contentDescription = stringResource(R.string.airship_radar_view),
            modifier = Modifier.size(18.dp)
        )
        Spacer(modifier = Modifier.size(8.dp))
        Text(text = stringResource(R.string.airship_radar_view), fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun ScanAgainButton(
    isRefreshing: Boolean,
    onRefreshPeers: () -> Unit
) {
    Button(
        onClick = onRefreshPeers,
        enabled = !isRefreshing,
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            containerColor = AirShipColors.AccentCyan,
            contentColor = AirShipColors.OnAccentForeground
        )
    ) {
        Text(
            text = if (isRefreshing) stringResource(R.string.airship_scanning) else stringResource(R.string.airship_scan_again),
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun EmptyRecipientsStatus(
    isRefreshing: Boolean,
    showBlimpLogo: Boolean,
    onRefreshPeers: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (showBlimpLogo) {
            BlimpLogo(size = 96.dp)
        }
        Text(
            text = stringResource(R.string.airship_no_nearby_users_found),
            color = AirShipColors.TextPrimary,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold
        )
        Text(
            text = stringResource(R.string.airship_make_sure_recipients_are_on_the_same_wi_fi_netwo),
            color = AirShipColors.TextSecondary,
            fontSize = 13.sp,
            textAlign = TextAlign.Center
        )
        ScanAgainButton(isRefreshing = isRefreshing, onRefreshPeers = onRefreshPeers)
    }
}

// -----------------------------------------------------------------------------
// 4. Radar & List Content Views
// -----------------------------------------------------------------------------

@Composable
private fun RadarSelectionContent(
    nearbyPeers: List<PeerBridgeModel>,
    isRefreshing: Boolean,
    onRefreshPeers: () -> Unit,
    onSelectPeer: (String) -> Unit,
    onSwitchToList: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)
    ) {
        PeerRadarView(
            nearbyPeers = nearbyPeers,
            onPeerSelected = { peer -> onSelectPeer(peer.identifier) }
        )
        ShowListModeButton(onClick = onSwitchToList)
        if (nearbyPeers.isEmpty() && isRefreshing) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                CircularProgressIndicator(
                    color = AirShipColors.AccentCyan,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(16.dp)
                )
                Text(
                    text = stringResource(R.string.airship_searching_for_nearby_users),
                    color = AirShipColors.TextSecondary,
                    fontSize = 14.sp
                )
            }
        } else if (nearbyPeers.isEmpty()) {
            EmptyRecipientsStatus(
                isRefreshing = isRefreshing,
                showBlimpLogo = false,
                onRefreshPeers = onRefreshPeers
            )
        } else {
            Text(
                text = stringResource(R.string.airship_tap_a_nearby_user_to_send),
                color = AirShipColors.TextSecondary,
                fontSize = 14.sp,
                fontWeight = FontWeight.Medium
            )
        }
    }
}

@Composable
private fun NearbyPeerOptionRow(
    peer: PeerBridgeModel,
    onSelectPeer: (String) -> Unit
) {
    val displayLabel = radarPeerDisplayLabel(peer).asString()
    val hapticFeedback = LocalHapticFeedback.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable {
                hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                onSelectPeer(peer.identifier)
            }
            .padding(vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        PeerEmojiAvatar(
            emoji = peer.avatarEmoji,
            size = 34.dp
        )
        Column(modifier = Modifier.weight(1f)) {
            Text(text = displayLabel, color = AirShipColors.TextPrimary, fontWeight = FontWeight.SemiBold)
            Text(text = formattedPeerSubtitle(peer), color = AirShipColors.TextSecondary, fontSize = 12.sp)
        }
        if (peer.isTrusted) {
            Icon(
                imageVector = Icons.Rounded.Favorite,
                contentDescription = stringResource(R.string.airship_trusted),
                tint = AirShipColors.AccentHeart,
                modifier = Modifier.size(16.dp)
            )
        }
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.Send,
            contentDescription = stringResource(R.string.airship_send_to_str, displayLabel),
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(22.dp)
        )
    }
}

@Composable
private fun ListSelectionContent(
    nearbyPeers: List<PeerBridgeModel>,
    isRefreshing: Boolean,
    onRefreshPeers: () -> Unit,
    onSelectPeer: (String) -> Unit,
    onSwitchToRadar: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        if (nearbyPeers.isEmpty()) {
            Spacer(modifier = Modifier.weight(1f))
            EmptyRecipientsStatus(
                isRefreshing = isRefreshing,
                showBlimpLogo = true,
                onRefreshPeers = onRefreshPeers
            )
            Spacer(modifier = Modifier.weight(1f))
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                    .padding(horizontal = 16.dp, vertical = 8.dp)
            ) {
                items(nearbyPeers, key = { it.identifier }) { peer ->
                    NearbyPeerOptionRow(peer = peer, onSelectPeer = onSelectPeer)
                }
            }
        }
        ShowRadarModeButton(onClick = onSwitchToRadar)
    }
}

// -----------------------------------------------------------------------------
// 5. Sending & Completed Transfer Views
// -----------------------------------------------------------------------------

@Composable
private fun transferProgressStatusLabel(progress: TransferProgressUpdate?): String =
    when (val phase = progress?.phase) {
        TransferProgressPhase.Connecting -> stringResource(R.string.airship_connecting_to_recipient)
        TransferProgressPhase.AwaitingApproval -> stringResource(R.string.airship_waiting_for_recipient_approval)
        is TransferProgressPhase.Transferring -> {
            val percent = (progress.fractionCompleted * 100f).toInt().coerceIn(0, 100)
            stringResource(R.string.airship_sending_package_num, percent)
        }
        TransferProgressPhase.Completed -> stringResource(R.string.airship_finishing_transfer)
        is TransferProgressPhase.Failed -> localizeRawErrorText(phase.message).asString()
        null -> stringResource(R.string.airship_sending_package)
    }

@Composable
private fun SendingProgressView(
    transferProgress: TransferProgressUpdate?,
    onCancelTransfer: () -> Unit
) {
    val hapticFeedback = LocalHapticFeedback.current
    val transferringFraction = if (transferProgress?.phase is TransferProgressPhase.Transferring) {
        transferProgress.fractionCompleted
    } else {
        null
    }
    Column(
        modifier = Modifier.fillMaxSize().padding(horizontal = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(18.dp, Alignment.CenterVertically)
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
            text = transferProgressStatusLabel(transferProgress),
            color = AirShipColors.AccentCyan,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold,
            textAlign = TextAlign.Center
        )
        OutlinedButton(
            onClick = {
                hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                onCancelTransfer()
            },
            shape = CircleShape,
            border = BorderStroke(1.dp, AirShipColors.DestructiveRed.copy(alpha = 0.6f)),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = AirShipColors.DestructiveRed)
        ) {
            Text(
                text = stringResource(R.string.airship_cancel_transfer),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 2.dp)
            )
        }
    }
}

@Composable
private fun CompletedTransferView(
    onCompleteDone: () -> Unit,
    onSendAgain: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxSize().padding(horizontal = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(18.dp, Alignment.CenterVertically)
    ) {
        Icon(
            imageVector = Icons.Rounded.CheckCircle,
            contentDescription = stringResource(R.string.airship_sent),
            tint = AirShipColors.StatusGreen,
            modifier = Modifier.size(64.dp)
        )
        Text(
            text = stringResource(R.string.airship_package_sent),
            color = AirShipColors.TextPrimary,
            fontSize = 22.sp,
            fontWeight = FontWeight.Bold
        )
        Button(
            onClick = onCompleteDone,
            modifier = Modifier.fillMaxWidth(),
            shape = CircleShape,
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.OnAccentForeground
            )
        ) {
            Text(
                text = stringResource(R.string.airship_done),
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(vertical = 6.dp)
            )
        }
        FilledTonalButton(
            onClick = onSendAgain,
            modifier = Modifier.fillMaxWidth(),
            shape = CircleShape,
            colors = ButtonDefaults.filledTonalButtonColors(
                containerColor = AirShipColors.SecondaryCardBackground,
                contentColor = AirShipColors.AccentCyan
            )
        ) {
            Text(
                text = stringResource(R.string.airship_send_again),
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(vertical = 6.dp)
            )
        }
    }
}

// -----------------------------------------------------------------------------
// 6. Full-Screen Select Recipient Screen
// -----------------------------------------------------------------------------

@Composable
private fun TransferErrorDialog(
    message: String,
    onDismiss: () -> Unit
) {
    val localizedMessage = localizeRawErrorText(message).asString()
    val rejectedPrefix = stringResource(R.string.airship_transfer_rejected_str, "").trim()
    val isRejected = message.contains("rejected", ignoreCase = true) ||
        (rejectedPrefix.isNotEmpty() && localizedMessage.startsWith(rejectedPrefix, ignoreCase = true))
    val dialogTitle = if (isRejected) {
        stringResource(R.string.airship_transfer_rejected)
    } else {
        stringResource(R.string.airship_transfer_error)
    }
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
                    text = dialogTitle,
                    color = AirShipColors.TextPrimary,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        text = {
            Text(
                text = localizedMessage,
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
internal fun SelectRecipientScreen(
    stagedItems: List<StagedItem>,
    nearbyPeers: List<PeerBridgeModel>,
    transferStatus: SendTransferStatus,
    transferProgress: TransferProgressUpdate? = null,
    isRefreshingPeers: Boolean,
    onRefreshPeers: () -> Unit,
    onSelectPeer: (String) -> Unit,
    onCancelTransfer: () -> Unit,
    onDismissError: () -> Unit,
    onCompleteDone: () -> Unit,
    onSendAgain: () -> Unit = {},
    onBack: () -> Unit,
    modifier: Modifier = Modifier
) {
    var displayMode by remember { mutableStateOf(PeerSelectorDisplayMode.Radar) }
    val totalStagedBytes = remember(stagedItems) { stagedItems.sumOf { it.byteSize } }

    BackHandler(onBack = onBack)

    if (transferStatus is SendTransferStatus.Error) {
        TransferErrorDialog(
            message = transferStatus.message,
            onDismiss = onDismissError
        )
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(AirShipColors.PrimaryDarkBackground)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        SelectRecipientTopBar(
            isRefreshing = isRefreshingPeers,
            onBack = onBack,
            onRefreshPeers = onRefreshPeers
        )
        PackageSummaryCard(
            itemCount = stagedItems.size,
            totalByteSize = totalStagedBytes
        )
        Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
            AnimatedContent(
                targetState = transferStatus,
                transitionSpec = {
                    (fadeIn(spring(stiffness = Spring.StiffnessMediumLow)) + scaleIn(initialScale = 0.96f))
                        .togetherWith(fadeOut(spring(stiffness = Spring.StiffnessMediumLow)) + scaleOut(targetScale = 0.96f))
                },
                label = "recipientTransferState"
            ) { activeStatus ->
                when (activeStatus) {
                    SendTransferStatus.Sending -> SendingProgressView(
                        transferProgress = transferProgress,
                        onCancelTransfer = onCancelTransfer
                    )
                    SendTransferStatus.Completed -> CompletedTransferView(
                        onCompleteDone = onCompleteDone,
                        onSendAgain = {
                            displayMode = PeerSelectorDisplayMode.Radar
                            onSendAgain()
                        }
                    )
                    else -> AnimatedContent(
                        targetState = displayMode,
                        transitionSpec = {
                            (fadeIn(spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessLow)) +
                                scaleIn(initialScale = 0.94f, animationSpec = spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessLow)))
                                .togetherWith(
                                    fadeOut(spring(stiffness = Spring.StiffnessMediumLow)) +
                                        scaleOut(targetScale = 0.94f)
                                )
                        },
                        label = "radarListDisplayMode"
                    ) { activeMode ->
                        when (activeMode) {
                            PeerSelectorDisplayMode.Radar -> RadarSelectionContent(
                                nearbyPeers = nearbyPeers,
                                isRefreshing = isRefreshingPeers,
                                onRefreshPeers = onRefreshPeers,
                                onSelectPeer = onSelectPeer,
                                onSwitchToList = { displayMode = PeerSelectorDisplayMode.List }
                            )
                            PeerSelectorDisplayMode.List -> ListSelectionContent(
                                nearbyPeers = nearbyPeers,
                                isRefreshing = isRefreshingPeers,
                                onRefreshPeers = onRefreshPeers,
                                onSelectPeer = onSelectPeer,
                                onSwitchToRadar = { displayMode = PeerSelectorDisplayMode.Radar }
                            )
                        }
                    }
                }
            }
        }
    }
}
