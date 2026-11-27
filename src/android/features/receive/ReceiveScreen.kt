package com.airship.features.receive

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.DownloadForOffline
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.BlimpLogo
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.SegmentedToggle
import com.airship.designsystem.airShipGlassSurface

private object ReceiveScreenMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 20.dp
    val WaitingLogoSize = 130.dp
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
private fun WaitingState(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.SectionSpacing, Alignment.CenterVertically)
    ) {
        BlimpLogo(size = ReceiveScreenMetrics.WaitingLogoSize)
        Text(
            text = "Waiting for your package...",
            color = AirShipColors.TextPrimary,
            fontSize = 20.sp,
            fontWeight = FontWeight.Medium
        )
        CircularProgressIndicator(color = AirShipColors.AccentCyan)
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
        Icon(
            imageVector = Icons.Rounded.Description,
            contentDescription = item.name,
            tint = AirShipColors.AccentCyan
        )
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = item.name,
                color = AirShipColors.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = "${item.byteSize / 1024} KB",
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp
            )
        }
        IconButton(onClick = { onDownloadItem(item.identifier) }) {
            val iconVector = if (item.isDownloaded) Icons.Rounded.CheckCircle else Icons.Rounded.DownloadForOffline
            val iconTint = if (item.isDownloaded) AirShipColors.StatusGreen else AirShipColors.AccentCyan
            val iconSize = if (item.isDownloaded) {
                ReceiveScreenMetrics.DownloadedIconSize
            } else {
                ReceiveScreenMetrics.DownloadIconSize
            }
            Icon(
                imageVector = iconVector,
                contentDescription = "Download",
                tint = iconTint,
                modifier = Modifier.size(iconSize)
            )
        }
    }
}

@Composable
private fun PackageReceivedState(
    items: List<ReceivedItem>,
    onDownloadItem: (String) -> Unit,
    onDownloadAll: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.PackageSpacing, Alignment.CenterVertically)
    ) {
        Text(
            text = "Package Received!",
            color = AirShipColors.TextPrimary,
            fontSize = 22.sp,
            fontWeight = FontWeight.Bold
        )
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
private fun CompletedState(modifier: Modifier = Modifier) {
    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(ReceiveScreenMetrics.PackageSpacing, Alignment.CenterVertically)
    ) {
        Icon(
            imageVector = Icons.Rounded.CheckCircle,
            contentDescription = "Done",
            tint = AirShipColors.StatusGreen,
            modifier = Modifier.size(ReceiveScreenMetrics.CompletedIconSize)
        )
        Text(
            text = "All Items Saved!",
            color = AirShipColors.TextPrimary,
            fontSize = 22.sp,
            fontWeight = FontWeight.Bold
        )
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
                is ReceiveScreenStatus.Waiting -> WaitingState(modifier = Modifier.weight(1f))
                is ReceiveScreenStatus.PackageReceived -> PackageReceivedState(
                    items = status.items,
                    onDownloadItem = { viewModel.downloadSingleItem(it) },
                    onDownloadAll = { viewModel.downloadAllItems() },
                    modifier = Modifier.weight(1f)
                )
                is ReceiveScreenStatus.Downloading -> DownloadingState(modifier = Modifier.weight(1f))
                is ReceiveScreenStatus.Completed -> CompletedState(modifier = Modifier.weight(1f))
            }
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
    }
}
