package com.airship.features.send

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.airShipGlassSurface

private object TextAttachmentSheetMetrics {
    val SheetPadding = 16.dp
    val SectionSpacing = 16.dp
    val EditorHeight = 220.dp
    val EditorInnerPadding = 16.dp
    val FooterSpacing = 12.dp
    val PasteIconSize = 16.dp
    val PasteContentSpacing = 6.dp
    val PasteHorizontalPadding = 14.dp
    val SubmitHorizontalPadding = 18.dp
    val ActionButtonVerticalPadding = 10.dp
    const val DisabledAlpha = 0.5f
}

private fun readClipboardPlainText(context: Context): String? {
    val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return null
    val primaryClip = clipboard.primaryClip ?: return null
    if (primaryClip.itemCount <= 0) return null
    return primaryClip.getItemAt(0).coerceToText(context)?.toString()
}

private fun appendClipboardText(currentDraft: String, clipboardText: String?): String {
    if (clipboardText.isNullOrEmpty()) return currentDraft
    return if (currentDraft.isEmpty()) clipboardText else currentDraft + clipboardText
}

@Composable
private fun TextSheetHeader(onCancel: () -> Unit) {
    Box(modifier = Modifier.fillMaxWidth()) {
        Text(
            text = "Cancel",
            color = AirShipColors.TextSecondary,
            fontSize = 15.sp,
            modifier = Modifier
                .align(Alignment.CenterStart)
                .clickable(onClick = onCancel)
                .padding(vertical = 4.dp)
        )
        Text(
            text = "Add Text",
            color = AirShipColors.TextPrimary,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.align(Alignment.Center)
        )
    }
}

@Composable
private fun TextEditorCard(
    draftText: String,
    onDraftTextChanged: (String) -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(TextAttachmentSheetMetrics.EditorHeight)
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .padding(TextAttachmentSheetMetrics.EditorInnerPadding)
    ) {
        if (draftText.isEmpty()) {
            Text(
                text = "Type or paste text to share...",
                color = AirShipColors.TextSecondary,
                fontSize = 15.sp
            )
        }
        BasicTextField(
            value = draftText,
            onValueChange = onDraftTextChanged,
            textStyle = TextStyle(color = AirShipColors.TextPrimary, fontSize = 15.sp),
            cursorBrush = SolidColor(AirShipColors.AccentCyan),
            modifier = Modifier.fillMaxSize()
        )
    }
}

@Composable
private fun PasteClipboardButton(onPaste: () -> Unit) {
    Row(
        modifier = Modifier
            .airShipGlassSurface(shape = CircleShape, shadowElevation = 6.dp)
            .clickable(onClick = onPaste)
            .padding(
                horizontal = TextAttachmentSheetMetrics.PasteHorizontalPadding,
                vertical = TextAttachmentSheetMetrics.ActionButtonVerticalPadding
            ),
        horizontalArrangement = Arrangement.spacedBy(TextAttachmentSheetMetrics.PasteContentSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = Icons.Rounded.ContentPaste,
            contentDescription = "Paste",
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(TextAttachmentSheetMetrics.PasteIconSize)
        )
        Text(
            text = "Paste",
            color = AirShipColors.AccentCyan,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium
        )
    }
}

@Composable
private fun SubmitTextButton(
    enabled: Boolean,
    onSubmit: () -> Unit
) {
    Box(
        modifier = Modifier
            .alpha(if (enabled) 1f else TextAttachmentSheetMetrics.DisabledAlpha)
            .clip(CircleShape)
            .background(AirShipColors.AccentCyan)
            .clickable(enabled = enabled, onClick = onSubmit)
            .padding(
                horizontal = TextAttachmentSheetMetrics.SubmitHorizontalPadding,
                vertical = TextAttachmentSheetMetrics.ActionButtonVerticalPadding
            ),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = "Add Text",
            color = AirShipColors.PrimaryDarkBackground,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}

@Composable
private fun TextSheetFooter(
    draftText: String,
    onPaste: () -> Unit,
    onSubmit: () -> Unit
) {
    val byteSize = draftText.toByteArray(Charsets.UTF_8).size.toLong()
    val canSubmit = draftText.isNotBlank()

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TextAttachmentSheetMetrics.FooterSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = formatStagedByteSize(byteSize),
            color = AirShipColors.TextSecondary,
            fontSize = 12.sp
        )
        Spacer(modifier = Modifier.weight(1f))
        PasteClipboardButton(onPaste = onPaste)
        SubmitTextButton(enabled = canSubmit, onSubmit = onSubmit)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SendTextAttachmentSheet(
    onDismiss: () -> Unit,
    onSubmitText: (String) -> Unit
) {
    val context = LocalContext.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    var draftText by remember { mutableStateOf("") }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = AirShipColors.PrimaryDarkBackground
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .imePadding()
                .padding(TextAttachmentSheetMetrics.SheetPadding),
            verticalArrangement = Arrangement.spacedBy(TextAttachmentSheetMetrics.SectionSpacing)
        ) {
            TextSheetHeader(onCancel = onDismiss)
            TextEditorCard(draftText = draftText, onDraftTextChanged = { draftText = it })
            TextSheetFooter(
                draftText = draftText,
                onPaste = { draftText = appendClipboardText(draftText, readClipboardPlainText(context)) },
                onSubmit = {
                    if (draftText.isNotBlank()) onSubmitText(draftText)
                }
            )
        }
    }
}
