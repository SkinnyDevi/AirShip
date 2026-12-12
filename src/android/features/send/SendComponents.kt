package com.airship.features.send

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.material.icons.rounded.Cancel
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Inbox
import androidx.compose.material.icons.rounded.InsertDriveFile
import androidx.compose.material.icons.rounded.Photo
import androidx.compose.material.icons.rounded.PhotoCamera
import androidx.compose.material.icons.rounded.Send
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.UiText
import com.airship.designsystem.airShipGlassSurface
import com.skdvcsm.airship.R
import java.util.Locale

private object SendComponentMetrics {
    val AttachmentButtonCornerRadius = 12.dp
    val AttachmentButtonIconSize = 20.dp
    val AttachmentButtonContentSpacing = 6.dp
    val AttachmentButtonVerticalPadding = 12.dp
    val AttachmentButtonHorizontalPadding = 4.dp
    val ActionRowSpacing = 12.dp
    val EmptyStateSpacing = 8.dp
    val EmptyStateIconSize = 36.dp
    val StagedItemSpacing = 12.dp
    val StagedItemVerticalPadding = 10.dp
    val StagedItemIconSize = 22.dp
    val StagingContainerMaxHeight = 640.dp
    val StagingContainerPadding = 16.dp
    val SendButtonVerticalPadding = 14.dp
    val SendButtonIconSpacing = 8.dp
    val SendButtonIconSize = 18.dp
    const val DisabledButtonAlpha = 0.5f
    const val BytesPerKilobyte = 1024L
    const val BytesPerMegabyte = 1024L * 1024L
}

internal fun formatSendActionTitle(itemCount: Int): UiText =
    if (itemCount == 1) {
        UiText.Resource(R.string.airship_send_1_item)
    } else {
        UiText.Resource(R.string.airship_send_num_items, itemCount)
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

private fun iconForStagedItem(typeLabel: String): ImageVector = when (typeLabel) {
    "Photo" -> Icons.Rounded.Photo
    "Camera" -> Icons.Rounded.PhotoCamera
    "Text" -> Icons.Rounded.Description
    else -> Icons.Rounded.InsertDriveFile
}

@Composable
private fun localizedStagedItemTypeLabel(typeLabel: String): String = when (typeLabel) {
    "Photo" -> stringResource(R.string.airship_photo)
    "Camera" -> stringResource(R.string.airship_camera)
    "Text" -> stringResource(R.string.airship_text)
    "File" -> stringResource(R.string.airship_file)
    else -> typeLabel
}

@Composable
private fun AttachmentButton(
    label: String,
    icon: ImageVector,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val shape = RoundedCornerShape(SendComponentMetrics.AttachmentButtonCornerRadius)
    Column(
        modifier = modifier
            .airShipGlassSurface(shape = shape, shadowElevation = 8.dp)
            .clickable(onClick = onClick)
            .padding(
                horizontal = SendComponentMetrics.AttachmentButtonHorizontalPadding,
                vertical = SendComponentMetrics.AttachmentButtonVerticalPadding
            ),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(SendComponentMetrics.AttachmentButtonContentSpacing)
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(SendComponentMetrics.AttachmentButtonIconSize)
        )
        Text(
            text = label,
            color = AirShipColors.AccentCyan,
            fontSize = 12.sp
        )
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
        AttachmentButton(stringResource(R.string.airship_photos), Icons.Rounded.Photo, Modifier.weight(1f), onPickPhotos)
        AttachmentButton(stringResource(R.string.airship_camera), Icons.Rounded.PhotoCamera, Modifier.weight(1f), onCaptureCamera)
        AttachmentButton(stringResource(R.string.airship_files), Icons.Rounded.Folder, Modifier.weight(1f), onPickFiles)
        AttachmentButton(stringResource(R.string.airship_text), Icons.Rounded.Description, Modifier.weight(1f), onAddText)
    }
}

@Composable
private fun EmptyStagingPlaceholder() {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(SendComponentMetrics.EmptyStateSpacing)
    ) {
        Icon(
            imageVector = Icons.Rounded.Inbox,
            contentDescription = stringResource(R.string.airship_empty_package),
            tint = AirShipColors.TextSecondary,
            modifier = Modifier.size(SendComponentMetrics.EmptyStateIconSize)
        )
        Text(
            text = stringResource(R.string.airship_no_files_selected),
            color = AirShipColors.TextSecondary,
            fontSize = 15.sp
        )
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
        horizontalArrangement = Arrangement.spacedBy(SendComponentMetrics.StagedItemSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = iconForStagedItem(item.typeLabel),
            contentDescription = localizedStagedItemTypeLabel(item.typeLabel),
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(SendComponentMetrics.StagedItemIconSize)
        )
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = item.name,
                color = AirShipColors.TextPrimary,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = formatStagedByteSize(item.byteSize),
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp
            )
        }
        Icon(
            imageVector = Icons.Rounded.Cancel,
            contentDescription = stringResource(R.string.airship_remove),
            tint = AirShipColors.TextSecondary,
            modifier = Modifier
                .size(SendComponentMetrics.StagedItemIconSize)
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
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .padding(SendComponentMetrics.StagingContainerPadding),
        contentAlignment = Alignment.Center
    ) {
        if (items.isEmpty()) {
            EmptyStagingPlaceholder()
        } else {
            LazyColumn(modifier = Modifier.fillMaxSize()) {
                items(items, key = { it.identifier }) { item ->
                    StagedItemRow(item = item, onRemoveItem = onRemoveItem)
                }
            }
        }
    }
}

@Composable
internal fun SendPackageActionButton(
    itemCount: Int,
    enabled: Boolean,
    onSendPackage: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else SendComponentMetrics.DisabledButtonAlpha)
            .clip(CircleShape)
            .background(AirShipColors.AccentCyan)
            .clickable(enabled = enabled, onClick = onSendPackage)
            .padding(vertical = SendComponentMetrics.SendButtonVerticalPadding),
        horizontalArrangement = Arrangement.spacedBy(
            SendComponentMetrics.SendButtonIconSpacing,
            Alignment.CenterHorizontally
        ),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Rounded.Send,
            contentDescription = stringResource(R.string.airship_send_package),
            tint = AirShipColors.PrimaryDarkBackground,
            modifier = Modifier.size(SendComponentMetrics.SendButtonIconSize)
        )
        Text(
            text = formatSendActionTitle(itemCount).asString(),
            color = AirShipColors.PrimaryDarkBackground,
            fontSize = 16.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}
