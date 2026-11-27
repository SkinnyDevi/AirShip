package com.airship.features.send

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Send
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.PeerBridgeModel
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.airShipGlassSurface

@Composable
private fun PeerSelectorHeader(
    isRefreshing: Boolean,
    onRefreshPeers: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = "Select Recipient",
            color = AirShipColors.TextPrimary,
            fontSize = 18.sp,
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
                    contentDescription = "Refresh peers",
                    tint = AirShipColors.AccentCyan
                )
            }
        }
    }
}

@Composable
private fun EmptyRecipientsPlaceholder(
    isRefreshing: Boolean,
    onRefreshPeers: () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(vertical = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            text = "No nearby users found",
            color = AirShipColors.TextPrimary,
            fontSize = 16.sp,
            fontWeight = FontWeight.SemiBold
        )
        Text(
            text = "Make sure recipients are on the same Wi-Fi network.",
            color = AirShipColors.TextSecondary,
            fontSize = 13.sp,
            textAlign = TextAlign.Center
        )
        Box(
            modifier = Modifier
                .clip(CircleShape)
                .background(AirShipColors.AccentCyan)
                .clickable(enabled = !isRefreshing, onClick = onRefreshPeers)
                .padding(horizontal = 24.dp, vertical = 10.dp)
        ) {
            Text(
                text = if (isRefreshing) "Scanning..." else "Scan Again",
                color = AirShipColors.PrimaryDarkBackground,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
    }
}

@Composable
private fun NearbyPeerOptionRow(
    peer: PeerBridgeModel,
    onSelectPeer: (String) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onSelectPeer(peer.identifier) }
            .padding(vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Rounded.AccountCircle,
            contentDescription = peer.displayAlias,
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(32.dp)
        )
        Column(modifier = Modifier.weight(1f)) {
            Text(text = peer.displayAlias, color = AirShipColors.TextPrimary, fontWeight = FontWeight.SemiBold)
            Text(text = peer.identifier, color = AirShipColors.TextSecondary, fontSize = 12.sp)
        }
        Icon(
            imageVector = Icons.Rounded.Send,
            contentDescription = "Send to ${peer.displayAlias}",
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(22.dp)
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SendPeerSelectorSheet(
    nearbyPeers: List<PeerBridgeModel>,
    transferStatus: SendTransferStatus,
    isRefreshingPeers: Boolean,
    onRefreshPeers: () -> Unit,
    onSelectPeer: (String) -> Unit,
    onCompleteDone: () -> Unit,
    onDismiss: () -> Unit
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = AirShipColors.PrimaryDarkBackground
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            PeerSelectorHeader(isRefreshing = isRefreshingPeers, onRefreshPeers = onRefreshPeers)
            when (transferStatus) {
                SendTransferStatus.Sending -> {
                    CircularProgressIndicator(color = AirShipColors.AccentCyan)
                    Text(text = "Sending package...", color = AirShipColors.AccentCyan, fontWeight = FontWeight.SemiBold)
                }
                SendTransferStatus.Completed -> {
                    Icon(
                        imageVector = Icons.Rounded.CheckCircle,
                        contentDescription = "Sent",
                        tint = AirShipColors.StatusGreen,
                        modifier = Modifier.size(56.dp)
                    )
                    Text(text = "Package Sent!", color = AirShipColors.TextPrimary, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(CircleShape)
                            .background(AirShipColors.AccentCyan)
                            .clickable(onClick = onCompleteDone)
                            .padding(vertical = 14.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(text = "Done", color = AirShipColors.PrimaryDarkBackground, fontWeight = FontWeight.SemiBold)
                    }
                }
                else -> {
                    if (transferStatus is SendTransferStatus.Error) {
                        Text(text = transferStatus.message, color = AirShipColors.DestructiveRed, fontSize = 13.sp)
                    }
                    if (nearbyPeers.isEmpty()) {
                        EmptyRecipientsPlaceholder(isRefreshing = isRefreshingPeers, onRefreshPeers = onRefreshPeers)
                    } else {
                        LazyColumn(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 280.dp)
                                .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                                .padding(horizontal = 16.dp, vertical = 8.dp)
                        ) {
                            items(nearbyPeers, key = { it.identifier }) { peer ->
                                NearbyPeerOptionRow(peer = peer, onSelectPeer = onSelectPeer)
                            }
                        }
                    }
                }
            }
        }
    }
}
