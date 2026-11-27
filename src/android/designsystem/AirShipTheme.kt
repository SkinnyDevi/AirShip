package com.airship.designsystem

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

object AirShipColors {
    val PrimaryDarkBackground = Color(0xFF14171F)
    val SecondaryCardBackground = Color(0xFF242933)
    val AccentCyan = Color(0xFF00D9F2)
    val AccentHeart = Color(0xFFFA426B)
    val TextPrimary = Color(0xFFFFFFFF)
    val TextSecondary = Color(0xFFB3B3B3)
    val StatusGreen = Color(0xFF34C759)
    val DestructiveRed = Color(0xFFFF3B30).copy(alpha = 0.8f)

    val GlassBaseTint = Color(0xFF141418).copy(alpha = 0.72f)
    val GlassSurfaceSheen = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.12f),
            Color.White.copy(alpha = 0.04f),
            Color.Black.copy(alpha = 0.08f)
        )
    )
    val GlassSpecularBorder = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.30f),
            Color.White.copy(alpha = 0.18f),
            Color.White.copy(alpha = 0.08f)
        )
    )
    val ActivePillFill = Color.White.copy(alpha = 0.16f)
    val ActivePillSpecularBorder = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.28f),
            Color.White.copy(alpha = 0.06f)
        )
    )
}

object AirShipDimens {
    val PillCornerRadius = 28.dp
    val CardCornerRadius = 16.dp
    val GlassBorderWidth = 1.dp
    val GlassShadowElevation = 12.dp
}

fun Modifier.airShipGlassSurface(
    shape: Shape,
    shadowElevation: Dp = AirShipDimens.GlassShadowElevation
): Modifier = this
    .shadow(
        elevation = shadowElevation,
        shape = shape,
        ambientColor = Color.Black.copy(alpha = 0.25f),
        spotColor = Color.Black.copy(alpha = 0.35f)
    )
    .clip(shape)
    .background(AirShipColors.GlassBaseTint)
    .background(AirShipColors.GlassSurfaceSheen)
    .border(
        width = AirShipDimens.GlassBorderWidth,
        brush = AirShipColors.GlassSpecularBorder,
        shape = shape
    )

private val DarkColorScheme = darkColorScheme(
    primary = AirShipColors.AccentCyan,
    background = AirShipColors.PrimaryDarkBackground,
    surface = AirShipColors.SecondaryCardBackground,
    onPrimary = AirShipColors.PrimaryDarkBackground,
    onBackground = AirShipColors.TextPrimary,
    onSurface = AirShipColors.TextPrimary
)

@Composable
fun AirShipTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = DarkColorScheme,
        content = content
    )
}
