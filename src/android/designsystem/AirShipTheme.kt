package com.airship.designsystem

import androidx.annotation.StringRes
import com.skdvcsm.airship.R
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

// -----------------------------------------------------------------------------
// 1. Appearance Mode & Scheme Resolution
// -----------------------------------------------------------------------------

enum class AppearanceMode(@param:StringRes val titleRes: Int, val storageValue: String) {
    Auto(titleRes = R.string.airship_auto, storageValue = "auto"),
    Light(titleRes = R.string.airship_light, storageValue = "light"),
    Dark(titleRes = R.string.airship_dark, storageValue = "dark");

    companion object {
        fun fromStorageValue(rawValue: String?): AppearanceMode =
            entries.firstOrNull { it.storageValue == rawValue } ?: Auto
    }
}

enum class ResolvedAppearanceScheme {
    Light,
    Dark
}

fun resolveAppearanceScheme(
    mode: AppearanceMode,
    isSystemInDarkTheme: Boolean
): ResolvedAppearanceScheme = when (mode) {
    AppearanceMode.Auto -> if (isSystemInDarkTheme) ResolvedAppearanceScheme.Dark else ResolvedAppearanceScheme.Light
    AppearanceMode.Light -> ResolvedAppearanceScheme.Light
    AppearanceMode.Dark -> ResolvedAppearanceScheme.Dark
}

// -----------------------------------------------------------------------------
// 2. Adaptive Color Palettes (matching iOS AirShipTheme)
// -----------------------------------------------------------------------------

@Immutable
data class AirShipPalette(
    val primaryBackground: Color,
    val secondaryCardBackground: Color,
    val accentCyan: Color,
    val accentHeart: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val onAccentForeground: Color,
    val statusGreen: Color,
    val destructiveRed: Color,
    val cardBorder: Color,
    val selectionHighlight: Color,
    val glassBaseTint: Color,
    val glassSurfaceSheen: Brush,
    val glassSpecularBorder: Brush,
    val activePillFill: Color,
    val activePillSpecularBorder: Brush
)

val DarkAirShipPalette = AirShipPalette(
    primaryBackground = Color(0xFF14171F),
    secondaryCardBackground = Color(0xFF242933),
    accentCyan = Color(0xFF00D9F2),
    accentHeart = Color(0xFFFA426B),
    textPrimary = Color(0xFFFFFFFF),
    textSecondary = Color(0xFFB3B3B3),
    onAccentForeground = Color(0xFF14171F),
    statusGreen = Color(0xFF34C759),
    destructiveRed = Color(0xFFFF3B30).copy(alpha = 0.85f),
    cardBorder = Color.White.copy(alpha = 0.10f),
    selectionHighlight = Color.White.copy(alpha = 0.16f),
    glassBaseTint = Color(0xFF141418).copy(alpha = 0.72f),
    glassSurfaceSheen = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.12f),
            Color.White.copy(alpha = 0.04f),
            Color.Black.copy(alpha = 0.08f)
        )
    ),
    glassSpecularBorder = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.30f),
            Color.White.copy(alpha = 0.18f),
            Color.White.copy(alpha = 0.08f)
        )
    ),
    activePillFill = Color.White.copy(alpha = 0.16f),
    activePillSpecularBorder = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.28f),
            Color.White.copy(alpha = 0.06f)
        )
    )
)

val LightAirShipPalette = AirShipPalette(
    primaryBackground = Color(0xFFE8EEF5),
    secondaryCardBackground = Color(0xFFFFFFFF),
    accentCyan = Color(0xFF008FB8),
    accentHeart = Color(0xFFE02957),
    textPrimary = Color(0xFF171C26),
    textSecondary = Color(0xFF566073),
    onAccentForeground = Color(0xFFFFFFFF),
    statusGreen = Color(0xFF1F9440),
    destructiveRed = Color(0xFFD93025),
    cardBorder = Color(0xFF171C26).copy(alpha = 0.08f),
    selectionHighlight = Color(0xFF008FB8).copy(alpha = 0.12f),
    glassBaseTint = Color.White.copy(alpha = 0.94f),
    glassSurfaceSheen = Brush.verticalGradient(
        colors = listOf(
            Color.White.copy(alpha = 0.70f),
            Color.White.copy(alpha = 0.30f),
            Color(0xFF171C26).copy(alpha = 0.02f)
        )
    ),
    glassSpecularBorder = Brush.verticalGradient(
        colors = listOf(
            Color(0xFF171C26).copy(alpha = 0.14f),
            Color(0xFF171C26).copy(alpha = 0.08f),
            Color(0xFF171C26).copy(alpha = 0.05f)
        )
    ),
    activePillFill = Color(0xFF008FB8).copy(alpha = 0.15f),
    activePillSpecularBorder = Brush.verticalGradient(
        colors = listOf(
            Color(0xFF008FB8).copy(alpha = 0.28f),
            Color(0xFF008FB8).copy(alpha = 0.10f)
        )
    )
)

fun paletteForScheme(scheme: ResolvedAppearanceScheme): AirShipPalette = when (scheme) {
    ResolvedAppearanceScheme.Light -> LightAirShipPalette
    ResolvedAppearanceScheme.Dark -> DarkAirShipPalette
}

val LocalAirShipPalette = staticCompositionLocalOf { DarkAirShipPalette }

// -----------------------------------------------------------------------------
// 3. Adaptive Theme Token Accessors & Dimensions
// -----------------------------------------------------------------------------

object AirShipColors {
    val PrimaryBackground: Color @Composable get() = LocalAirShipPalette.current.primaryBackground
    val PrimaryDarkBackground: Color @Composable get() = LocalAirShipPalette.current.primaryBackground
    val SecondaryCardBackground: Color @Composable get() = LocalAirShipPalette.current.secondaryCardBackground
    val AccentCyan: Color @Composable get() = LocalAirShipPalette.current.accentCyan
    val AccentHeart: Color @Composable get() = LocalAirShipPalette.current.accentHeart
    val TextPrimary: Color @Composable get() = LocalAirShipPalette.current.textPrimary
    val TextSecondary: Color @Composable get() = LocalAirShipPalette.current.textSecondary
    val OnAccentForeground: Color @Composable get() = LocalAirShipPalette.current.onAccentForeground
    val StatusGreen: Color @Composable get() = LocalAirShipPalette.current.statusGreen
    val DestructiveRed: Color @Composable get() = LocalAirShipPalette.current.destructiveRed
    val CardBorder: Color @Composable get() = LocalAirShipPalette.current.cardBorder
    val SelectionHighlight: Color @Composable get() = LocalAirShipPalette.current.selectionHighlight
    val GlassBaseTint: Color @Composable get() = LocalAirShipPalette.current.glassBaseTint
    val GlassSurfaceSheen: Brush @Composable get() = LocalAirShipPalette.current.glassSurfaceSheen
    val GlassSpecularBorder: Brush @Composable get() = LocalAirShipPalette.current.glassSpecularBorder
    val ActivePillFill: Color @Composable get() = LocalAirShipPalette.current.activePillFill
    val ActivePillSpecularBorder: Brush @Composable get() = LocalAirShipPalette.current.activePillSpecularBorder
}

object AirShipDimens {
    val PillCornerRadius = 28.dp
    val CardCornerRadius = 16.dp
    val GlassBorderWidth = 1.dp
    val GlassShadowElevation = 12.dp
}

@Composable
fun Modifier.airShipGlassSurface(
    shape: Shape,
    shadowElevation: Dp = AirShipDimens.GlassShadowElevation
): Modifier {
    val palette = LocalAirShipPalette.current
    return this
        .shadow(
            elevation = shadowElevation,
            shape = shape,
            ambientColor = Color.Black.copy(alpha = 0.20f),
            spotColor = Color.Black.copy(alpha = 0.28f)
        )
        .clip(shape)
        .background(palette.glassBaseTint)
        .background(palette.glassSurfaceSheen)
        .border(
            width = AirShipDimens.GlassBorderWidth,
            brush = palette.glassSpecularBorder,
            shape = shape
        )
}

// -----------------------------------------------------------------------------
// 4. Root Material 3 Theme Wrapper
// -----------------------------------------------------------------------------

private fun buildMaterialColorScheme(scheme: ResolvedAppearanceScheme, palette: AirShipPalette) =
    when (scheme) {
        ResolvedAppearanceScheme.Dark -> darkColorScheme(
            primary = palette.accentCyan,
            background = palette.primaryBackground,
            surface = palette.secondaryCardBackground,
            onPrimary = palette.onAccentForeground,
            onBackground = palette.textPrimary,
            onSurface = palette.textPrimary
        )
        ResolvedAppearanceScheme.Light -> lightColorScheme(
            primary = palette.accentCyan,
            background = palette.primaryBackground,
            surface = palette.secondaryCardBackground,
            onPrimary = palette.onAccentForeground,
            onBackground = palette.textPrimary,
            onSurface = palette.textPrimary
        )
    }

@Composable
fun AirShipTheme(
    appearanceMode: AppearanceMode = AppearanceMode.Auto,
    content: @Composable () -> Unit
) {
    val resolvedScheme = resolveAppearanceScheme(appearanceMode, isSystemInDarkTheme())
    val palette = paletteForScheme(resolvedScheme)
    val materialScheme = buildMaterialColorScheme(resolvedScheme, palette)

    CompositionLocalProvider(LocalAirShipPalette provides palette) {
        MaterialTheme(
            colorScheme = materialScheme,
            content = content
        )
    }
}
