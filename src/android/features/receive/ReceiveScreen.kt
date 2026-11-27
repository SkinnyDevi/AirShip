package com.airship.features.receive

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.DownloadForOffline
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.PeerBridgeModel
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.BlimpLogo
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.SegmentedToggle
import com.airship.designsystem.airShipGlassSurface
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

private object ReceiveScreenMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 20.dp
    val RadarBoxSize = 290.dp
    val RadarLogoSize = 104.dp
    const val PeerOrbitRadiusDp = 112f
    val PeerNodeIconSize = 32.dp
    val PackageSpacing = 16.dp
    val PackageListMaxHeight = 300.dp
    val PackageListPadding = 16.dp
    val RowSpacing = 12.dp
    val RowVerticalPadding = 8.dp
    val DownloadIconSize = 24.dp
    val DownloadedIconSize = 22.dp
    val PrimaryButtonVerticalPadding = 14.dp
    val DownloadingSpacing = 18.dp
    val CompletedIconSize = 56.dp
}

@Composable
private fun RadarRingsCanvas(modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.fillMaxSize()) {
        val outerRadius = size.minDimension * 0.46f
        val innerRadius = size.minDimension * 0.30f
        drawCircle(
            color = AirShipColors.AccentCyan.copy(alpha = 0.14f),
            radius = outerRadius,
            style = Stroke(width = 1.5.dp.toPx())
        )
        drawCircle(
            color = AirShipColors.AccentCyan.copy(alpha = 0.22f),
            radius = innerRadius,
            style = Stroke(width = 1.dp.toPx())
        )
    }
}

@Composable
private fun OrbitalPeerNode(
    peer: PeerBridgeModel,
    index: Int,
    totalCount: Int
) {
    val angleRadians = (2.0 * PI * index / totalCount.coerceAtLeast(1)) - (PI / 2.0)
    val offsetX = (cos(angleRadians) * ReceiveScreenMetrics.PeerOrbitRadiusDp).dp
    val offsetY = (sin(angleRadians) * ReceiveScreenMetrics.PeerOrbitRadiusDp).dp

    Column(
        modifier = Modifier
            .offset(x = offsetX, y = offsetY)
            .widthIn(max = 88.dp)
            .airShipGlassSurface(shape = RoundedCornerShape(14.dp), shadowElevation = 8.dp)
            .padding(horizontal = 8.dp, vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Icon(
            imageVector = Icons.Rounded.AccountCircle,
            contentDescription = peer.displayAlias,
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(ReceiveScreenMetrics.PeerNodeIconSize)
        )
        Text(
            text = peer.displayAlias,
            color = AirShipColors.TextPrimary,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun RefreshPeersPillButton(
    isRefreshing: Boolean,
    onRefresh: () -> Unit
) {
    Row(
        modifier = Modifier
            .airShipGlassSurface(shape = CircleShape, shadowElevation = 6.dp)
            .clickable(enabled = !isRefreshing, onClick = onRefresh)
            .padding(horizontal = 18.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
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
                contentDescription = "Refresh",
                tint = AirShipColors.AccentCyan,
                modifier = Modifier.size(18.dp)
            )
        }
        Text(
            text = if (isRefreshing) "Searching..." else "Refresh",
            color = AirShipColors.AccentCyan,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun WaitingState(
    localUserNameId: String,
    nearbyPeers: List<PeerBridgeModel>,
    isRefreshing: Boolean,
    errorMessage: String?,
    onRefreshPeers: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)
    ) {
        Box(
            modifier = Modifier.size(ReceiveScreenMetrics.RadarBoxSize),
            contentAlignment = Alignment.Center
        ) {
            RadarRingsCanvas()
            BlimpLogo(size = ReceiveScreenMetrics.RadarLogoSize)
            nearbyPeers.forEachIndexed { index, peer ->
                OrbitalPeerNode(peer = peer, index = index, totalCount = nearbyPeers.size)
            }
        }
        if (nearbyPeers.isEmpty()) {
            Text(
                text = "No nearby users found",
                color = AirShipColors.TextPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold
            )
            Text(
                text = "Make sure devices are on the same Wi-Fi network.",
                color = AirShipColors.TextSecondary,
                fontSize = 13.sp,
                textAlign = TextAlign.Center
            )
        } else {
            Text(
                text = "Waiting for your package...",
                color = AirShipColors.TextPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.Medium
            )
        }
        RefreshPeersPillButton(isRefreshing = isRefreshing, onRefresh = onRefreshPeers)
        if (localUserNameId.isNotBlank()) {
            Text(
                text = localUserNameId,
                color = AirShipColors.AccentCyan,
                fontSize = 12.sp,
                fontFamily = FontFamily.Monospace,
                modifier = Modifier
                    .airShipGlassSurface(shape = CircleShape, shadowElevation = 4.dp)
                    .padding(horizontal = 16.dp, vertical = 8.dp)
            )
        }
        if (errorMessage != null) {
            Text(text = errorMessage, color = AirShipColors.DestructiveRed, fontSize = 12.sp)
        }
    }
}

@Composable
private fun ReceivedPackageRow(
    item: ReceivedItem,
    onDownloadItem: (String) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = ReceiveScreenMetrics.RowVerticalPadding),
        horizontalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.RowSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(imageVector = Icons.Rounded.Description, contentDescription = item.name, tint = AirShipColors.AccentCyan)
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(text = item.name, color = AirShipColors.TextPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(text = "${item.byteSize / 1024} KB", color = AirShipColors.TextSecondary, fontSize = 12.sp)
        }
        IconButton(onClick = { onDownloadItem(item.identifier) }) {
            val iconVector = if (item.isDownloaded) Icons.Rounded.CheckCircle else Icons.Rounded.DownloadForOffline
            val iconTint = if (item.isDownloaded) AirShipColors.StatusGreen else AirShipColors.AccentCyan
            val iconSize = if (item.isDownloaded) ReceiveScreenMetrics.DownloadedIconSize else ReceiveScreenMetrics.DownloadIconSize
            Icon(imageVector = iconVector, contentDescription = "Download", tint = iconTint, modifier = Modifier.size(iconSize))
        }
    }
}

@Composable
private fun PackageReceivedState(
    senderAlias: String?,
    items: List<ReceivedItem>,
    onDownloadItem: (String) -> Unit,
    onDownloadAll: () -> Unit,
    onDecline: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.PackageSpacing, Alignment.CenterVertically)
    ) {
        Text(text = "Package Received!", color = AirShipColors.TextPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        if (senderAlias != null) {
            Text(text = "From $senderAlias", color = AirShipColors.AccentCyan, fontSize = 14.sp)
        }
        LazyColumn(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = ReceiveScreenMetrics.PackageListMaxHeight)
                .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                .padding(ReceiveScreenMetrics.PackageListPadding)
        ) {
            items(items, key = { it.identifier }) { item ->
                ReceivedPackageRow(item = item, onDownloadItem = onDownloadItem)
            }
        }
        Button(
            onClick = onDownloadAll,
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(vertical = ReceiveScreenMetrics.PrimaryButtonVerticalPadding),
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.PrimaryDarkBackground
            ),
            shape = CircleShape
        ) {
            Text(text = "Download All", fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .airShipGlassSurface(shape = CircleShape, shadowElevation = 4.dp)
                .clickable(onClick = onDecline)
                .padding(vertical = 10.dp),
            contentAlignment = Alignment.Center
        ) {
            Text(text = "Decline", color = AirShipColors.TextSecondary, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun DownloadingState(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.DownloadingSpacing, Alignment.CenterVertically)
    ) {
        CircularProgressIndicator(color = AirShipColors.AccentCyan)
        Text(
            text = "Downloading package...",
            color = AirShipColors.AccentCyan,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun CompletedState(
    savedItems: List<ReceivedItem>,
    onDone: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.PackageSpacing, Alignment.CenterVertically)
    ) {
        Icon(
            imageVector = Icons.Rounded.CheckCircle,
            contentDescription = "Done",
            tint = AirShipColors.StatusGreen,
            modifier = Modifier.size(ReceiveScreenMetrics.CompletedIconSize)
        )
        Text(text = "All Items Saved!", color = AirShipColors.TextPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        if (savedItems.isNotEmpty()) {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 220.dp)
                    .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                    .padding(ReceiveScreenMetrics.PackageListPadding)
            ) {
                items(savedItems, key = { it.identifier }) { item ->
                    Column(modifier = Modifier.padding(vertical = 6.dp)) {
                        Text(text = item.name, color = AirShipColors.TextPrimary, fontWeight = FontWeight.Medium)
                        val subtitle = item.textContent ?: item.savedFilePath ?: "${item.byteSize / 1024} KB"
                        Text(text = subtitle, color = AirShipColors.TextSecondary, fontSize = 12.sp, maxLines = 2)
                    }
                }
            }
        }
        Button(
            onClick = onDone,
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(vertical = ReceiveScreenMetrics.PrimaryButtonVerticalPadding),
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.PrimaryDarkBackground
            ),
            shape = CircleShape
        ) {
            Text(text = "Done", fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
fun ReceiveScreen(
    viewModel: ReceiveViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()

    LaunchedEffect(Unit) {
        viewModel.startObserving()
    }

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryDarkBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(ReceiveScreenMetrics.ScreenPadding),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.SectionSpacing)
        ) {
            SegmentedToggle(
                selectedOption = uiState.selectedMode,
                onOptionSelected = { viewModel.updateSelectedMode(it) }
            )
            when (val status = uiState.screenStatus) {
                is ReceiveScreenStatus.Waiting -> WaitingState(
                    localUserNameId = uiState.localUserNameId,
                    nearbyPeers = uiState.nearbyPeers,
                    isRefreshing = uiState.isRefreshingPeers,
                    errorMessage = uiState.errorMessage,
                    onRefreshPeers = viewModel::refreshNearbyPeers,
                    modifier = Modifier.weight(1f)
                )
                is ReceiveScreenStatus.PackageReceived -> PackageReceivedState(
                    senderAlias = uiState.senderAlias,
                    items = status.items,
                    onDownloadItem = viewModel::downloadSingleItem,
                    onDownloadAll = viewModel::downloadAllItems,
                    onDecline = viewModel::declineIncomingPackage,
                    modifier = Modifier.weight(1f)
                )
                is ReceiveScreenStatus.Downloading -> DownloadingState(modifier = Modifier.weight(1f))
                is ReceiveScreenStatus.Completed -> CompletedState(
                    savedItems = uiState.savedItems,
                    onDone = viewModel::resetToWaiting,
                    modifier = Modifier.weight(1f)
                )
            }
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
    }
}
