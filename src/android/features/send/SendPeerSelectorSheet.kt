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
import com.airship.designsystem.AirShipIcon
import com.airship.designsystem.AirShipLocalization
import com.airship.designsystem.BlimpLogo
import com.airship.designsystem.PeerEmojiAvatar
import com.airship.designsystem.PeerRadarView
import com.airship.designsystem.airShipGlassSurface
import com.airship.designsystem.localizedErrorMessage
import com.airship.designsystem.localizedString
import com.airship.designsystem.radarPeerDisplayLabel
import com.airship.designsystem.localizedFormat

// -----------------------------------------------------------------------------
// 1. Display Mode Enum & Formatting Helpers
// -----------------------------------------------------------------------------

enum class PeerSelectorDisplayMode {
    Radar,
    List
}

internal fun formatReadyToSendSummary(itemCount: Int): String =
    if (itemCount == 1) {
        AirShipLocalization.string("Ready to send 1 item")
    } else {
        AirShipLocalization.format("Ready to send %d items", itemCount)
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
                contentDescription = localizedString("Back"),
                tint = AirShipColors.TextPrimary
            )
        }
        Text(
            text = localizedString("Select Recipient"),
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
                    contentDescription = localizedString("Refresh peers"),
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
            contentDescription = localizedString("Package"),
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(26.dp)
        )
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = formatReadyToSendSummary(itemCount),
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
            contentDescription = localizedString("Show nearby users in a list"),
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
            contentDescription = localizedString("Radar View"),
            modifier = Modifier.size(18.dp)
        )
        Spacer(modifier = Modifier.size(8.dp))
        Text(text = localizedString("Radar View"), fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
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
            text = if (isRefreshing) localizedString("Scanning...") else localizedString("Scan Again"),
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
            text = localizedString("No nearby users found"),
            color = AirShipColors.TextPrimary,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold
        )
        Text(
            text = localizedString("Make sure recipients are on the same Wi-Fi network."),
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
                    text = localizedString("Searching for nearby users..."),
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
                text = localizedString("Tap a nearby user to send"),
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
    val displayLabel = radarPeerDisplayLabel(peer)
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
                contentDescription = localizedString("Trusted"),
                tint = AirShipColors.AccentHeart,
                modifier = Modifier.size(16.dp)
            )
        }
        Icon(
            imageVector = AirShipIcon,
            contentDescription = localizedFormat("Send to %s", displayLabel),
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

private fun transferProgressStatusLabel(progress: TransferProgressUpdate?): String =
    when (val phase = progress?.phase) {
        TransferProgressPhase.Connecting -> AirShipLocalization.string("Connecting to recipient...")
        TransferProgressPhase.AwaitingApproval -> AirShipLocalization.string("Waiting for recipient approval...")
        is TransferProgressPhase.Transferring -> {
            val percent = (progress.fractionCompleted * 100f).toInt().coerceIn(0, 100)
            AirShipLocalization.format("Sending package (%d%%)...", percent)
        }
        TransferProgressPhase.Completed -> AirShipLocalization.string("Finishing transfer...")
        is TransferProgressPhase.Failed -> phase.message
        null -> AirShipLocalization.string("Sending package...")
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
                text = localizedString("Cancel Transfer"),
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
            contentDescription = localizedString("Sent"),
            tint = AirShipColors.StatusGreen,
            modifier = Modifier.size(64.dp)
        )
        Text(
            text = localizedString("Package Sent!"),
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
                text = localizedString("Done"),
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
                text = localizedString("Send Again"),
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
    val localizedMessage = localizedErrorMessage(message)
    val rejectedPrefix = localizedString("Transfer rejected: %s").substringBefore("%").trim()
    val isRejected = message.contains("rejected", ignoreCase = true) ||
        (rejectedPrefix.isNotEmpty() && localizedMessage.startsWith(rejectedPrefix, ignoreCase = true))
    val dialogTitle = if (isRejected) {
        localizedString("Transfer Rejected")
    } else {
        localizedString("Transfer Error")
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
                Text(text = localizedString("OK"), color = AirShipColors.AccentCyan, fontWeight = FontWeight.SemiBold)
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
