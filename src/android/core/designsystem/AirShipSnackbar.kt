package com.airship.designsystem

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.SnackbarData
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.SnackbarVisuals
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.skdvcsm.airship.R

enum class AirShipSnackbarTone {
    Success,
    Error,
    Info
}

data class AirShipSnackbarVisuals(
    override val message: String,
    val tone: AirShipSnackbarTone = AirShipSnackbarTone.Info,
    override val actionLabel: String? = null,
    override val withDismissAction: Boolean = true,
    override val duration: SnackbarDuration = SnackbarDuration.Short
) : SnackbarVisuals

suspend fun SnackbarHostState.showAirShipSnackbar(
    message: String,
    tone: AirShipSnackbarTone,
    actionLabel: String? = null,
    withDismissAction: Boolean = true,
    duration: SnackbarDuration = SnackbarDuration.Short
): SnackbarResult {
    currentSnackbarData?.dismiss()
    return showSnackbar(
        AirShipSnackbarVisuals(
            message = message,
            tone = tone,
            actionLabel = actionLabel,
            withDismissAction = withDismissAction,
            duration = duration
        )
    )
}

fun resolveSnackbarTone(snackbarData: SnackbarData): AirShipSnackbarTone =
    (snackbarData.visuals as? AirShipSnackbarVisuals)?.tone ?: AirShipSnackbarTone.Info

@Composable
private fun accentColorForTone(tone: AirShipSnackbarTone): Color = when (tone) {
    AirShipSnackbarTone.Success -> AirShipColors.StatusGreen
    AirShipSnackbarTone.Error -> AirShipColors.DestructiveRed
    AirShipSnackbarTone.Info -> AirShipColors.AccentCyan
}

private fun iconForTone(tone: AirShipSnackbarTone): ImageVector = when (tone) {
    AirShipSnackbarTone.Success -> Icons.Rounded.CheckCircle
    AirShipSnackbarTone.Error -> Icons.Rounded.ErrorOutline
    AirShipSnackbarTone.Info -> Icons.Rounded.Info
}

@Composable
private fun iconContentDescriptionForTone(tone: AirShipSnackbarTone): String = when (tone) {
    AirShipSnackbarTone.Success -> stringResource(R.string.airship_success)
    AirShipSnackbarTone.Error -> stringResource(R.string.airship_error)
    AirShipSnackbarTone.Info -> stringResource(R.string.airship_info)
}

@Composable
fun AirShipSnackbarCard(
    snackbarData: SnackbarData,
    modifier: Modifier = Modifier
) {
    val tone = resolveSnackbarTone(snackbarData)
    val accentColor = accentColorForTone(tone)
    val shape = RoundedCornerShape(AirShipDimens.CardCornerRadius)

    Row(
        modifier = modifier
            .widthIn(max = 520.dp)
            .fillMaxWidth()
            .shadow(
                elevation = AirShipDimens.GlassShadowElevation,
                shape = shape,
                ambientColor = Color.Black.copy(alpha = 0.24f),
                spotColor = Color.Black.copy(alpha = 0.34f)
            )
            .clip(shape)
            .background(AirShipColors.SecondaryCardBackground.copy(alpha = 0.96f))
            .background(AirShipColors.GlassSurfaceSheen)
            .border(
                width = AirShipDimens.GlassBorderWidth,
                brush = AirShipColors.GlassSpecularBorder,
                shape = shape
            )
            .padding(start = 14.dp, top = 10.dp, end = 8.dp, bottom = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(28.dp)
                .clip(CircleShape)
                .background(accentColor.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = iconForTone(tone),
                contentDescription = iconContentDescriptionForTone(tone),
                tint = accentColor,
                modifier = Modifier.size(18.dp)
            )
        }
        Text(
            text = localizeRawErrorText(snackbarData.visuals.message).asString(),
            color = AirShipColors.TextPrimary,
            fontSize = 14.sp,
            fontWeight = FontWeight.Medium,
            modifier = Modifier.weight(1f)
        )
        val actionLabel = snackbarData.visuals.actionLabel
        if (!actionLabel.isNullOrBlank()) {
            TextButton(
                onClick = { snackbarData.performAction() },
                contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)
            ) {
                Text(
                    text = actionLabel,
                    color = AirShipColors.TextSecondary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
        if (snackbarData.visuals.withDismissAction) {
            IconButton(
                onClick = { snackbarData.dismiss() },
                modifier = Modifier.size(32.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = stringResource(R.string.airship_dismiss),
                    tint = AirShipColors.TextSecondary,
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

@Composable
fun AirShipSnackbarHost(
    hostState: SnackbarHostState,
    modifier: Modifier = Modifier,
    bottomPaddingWithoutKeyboard: Dp = 84.dp,
    bottomPaddingWithKeyboard: Dp = 16.dp
) {
    val isKeyboardVisible = WindowInsets.ime.getBottom(LocalDensity.current) > 0
    val bottomPadding = if (isKeyboardVisible) bottomPaddingWithKeyboard else bottomPaddingWithoutKeyboard

    SnackbarHost(
        hostState = hostState,
        modifier = modifier
            .imePadding()
            .padding(start = 16.dp, end = 16.dp, bottom = bottomPadding)
    ) { snackbarData ->
        AirShipSnackbarCard(snackbarData = snackbarData)
    }
}
