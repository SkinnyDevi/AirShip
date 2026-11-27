package com.airship.features.send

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import java.util.Locale

private object SendComponentMetrics {
    val AttachmentButtonCornerRadius = 12.dp
    val AttachmentButtonIconSize = 20.dp
    val AttachmentButtonContentSpacing = 6.dp
    val AttachmentButtonPadding = PaddingValues(horizontal = 4.dp, vertical = 12.dp)
    val ActionRowSpacing = 12.dp
    val StagedItemVerticalPadding = 10.dp
    val StagedItemRemoveIconSize = 22.dp
    val StagingContainerMaxHeight = 640.dp
    val StagingContainerPadding = 16.dp
    const val StagingContainerAlpha = 0.6f
    const val BytesPerKilobyte = 1024L
    const val BytesPerMegabyte = 1024L * 1024L
}

internal fun formatStagedByteSize(byteSize: Long): String {
    val safeSize = byteSize.coerceAtLeast(0L)
    if (safeSize < SendComponentMetrics.BytesPerKilobyte) return "$safeSize B"
    if (safeSize < SendComponentMetrics.BytesPerMegabyte) {
        return "${safeSize / SendComponentMetrics.BytesPerKilobyte} KB"
    }
    val megabytes = safeSize.toDouble() / SendComponentMetrics.BytesPerMegabyte
    return String.format(Locale.US, "%.1f MB", megabytes)
}

@Composable
private fun AttachmentButton(
    label: String,
    icon: ImageVector,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Button(
        onClick = onClick,
        modifier = modifier,
        contentPadding = SendComponentMetrics.AttachmentButtonPadding,
        colors = ButtonDefaults.buttonColors(
            containerColor = AirShipColors.SecondaryCardBackground,
            contentColor = AirShipColors.AccentCyan
        ),
        shape = RoundedCornerShape(SendComponentMetrics.AttachmentButtonCornerRadius)
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(SendComponentMetrics.AttachmentButtonContentSpacing)
        ) {
            Icon(
                imageVector = icon,
                contentDescription = label,
                modifier = Modifier.size(SendComponentMetrics.AttachmentButtonIconSize)
            )
            Text(text = label, fontSize = 15.sp)
        }
    }
}

@Composable
internal fun AttachmentActionRow(
    onPickPhotos: () -> Unit,
    onCaptureCamera: () -> Unit,
    onPickFiles: () -> Unit,
    onAddText: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(SendComponentMetrics.ActionRowSpacing)
    ) {
        AttachmentButton("Photos", icon = Icons.Default.PhotoLibrary, Modifier.weight(1f), onPickPhotos)
        AttachmentButton("Camera", icon = Icons.Default.PhotoCamera, Modifier.weight(1f), onCaptureCamera)
        AttachmentButton("Files", icon = Icons.Default.Folder, Modifier.weight(1f), onPickFiles)
        AttachmentButton("Text", icon = Icons.Default.TextFields, Modifier.weight(1f), onAddText)
    }
}

@Composable
private fun StagedItemRow(
    item: StagedItem,
    onRemoveItem: (String) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = SendComponentMetrics.StagedItemVerticalPadding),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column {
            Text(text = item.name, color = AirShipColors.TextPrimary, fontWeight = FontWeight.Medium)
            Text(
                text = formatStagedByteSize(item.byteSize),
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp
            )
        }
        Icon(
            imageVector = Icons.Default.Close,
            contentDescription = "Remove",
            tint = AirShipColors.TextSecondary,
            modifier = Modifier
                .size(SendComponentMetrics.StagedItemRemoveIconSize)
                .clickable { onRemoveItem(item.identifier) }
        )
    }
}

@Composable
internal fun StagingContainer(
    items: List<StagedItem>,
    onRemoveItem: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(max = SendComponentMetrics.StagingContainerMaxHeight)
            .clip(RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .background(AirShipColors.SecondaryCardBackground.copy(alpha = SendComponentMetrics.StagingContainerAlpha))
            .padding(SendComponentMetrics.StagingContainerPadding),
        contentAlignment = Alignment.Center
    ) {
        if (items.isEmpty()) {
            Text(text = "No files selected", color = AirShipColors.TextSecondary, fontSize = 15.sp)
        } else {
            LazyColumn(modifier = Modifier.fillMaxSize()) {
                items(items, key = { it.identifier }) { item ->
                    StagedItemRow(item = item, onRemoveItem = onRemoveItem)
                }
            }
        }
    }
}
