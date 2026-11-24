package com.airship.designsystem

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

enum class AppNavigationTab(
    val title: String,
    val icon: ImageVector
) {
    Transfer("Transfer", Icons.Default.Home),
    TrustList("Social", Icons.Default.AccountCircle),
    Settings("Settings", Icons.Default.Settings)
}

private object FloatingBottomBarMetrics {
    val MaxBarWidth = 480.dp
    val BarInnerPadding = 6.dp
    val TabVerticalPadding = 8.dp
    val IconSize = 20.dp
    val IconLabelSpacing = 3.dp
    val GlassBorderWidth = 1.dp
    val GlassShadowElevation = 16.dp
    const val ActivePillScaleWhileDragging = 1.06f
    const val MaxNormalizedPosition = 0.999f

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

internal fun resolveNavigationTab(
    horizontalOffsetPx: Float,
    totalBarWidthPx: Float
): AppNavigationTab? {
    val availableTabs = AppNavigationTab.entries
    if (totalBarWidthPx <= 0f || availableTabs.isEmpty()) return null

    val normalizedPosition = (horizontalOffsetPx / totalBarWidthPx)
        .coerceIn(0f, FloatingBottomBarMetrics.MaxNormalizedPosition)
    val targetIndex = (normalizedPosition * availableTabs.size).toInt()
    return availableTabs.getOrNull(targetIndex)
}

private fun <T> bouncySpringSpec() = spring<T>(
    dampingRatio = Spring.DampingRatioLowBouncy,
    stiffness = Spring.StiffnessMediumLow
)

private fun Modifier.glassCapsuleSurface(): Modifier = this
    .shadow(
        elevation = FloatingBottomBarMetrics.GlassShadowElevation,
        shape = CircleShape,
        ambientColor = Color.Black.copy(alpha = 0.25f),
        spotColor = Color.Black.copy(alpha = 0.35f)
    )
    .clip(CircleShape)
    .background(FloatingBottomBarMetrics.GlassBaseTint)
    .background(FloatingBottomBarMetrics.GlassSurfaceSheen)
    .border(
        width = FloatingBottomBarMetrics.GlassBorderWidth,
        brush = FloatingBottomBarMetrics.GlassSpecularBorder,
        shape = CircleShape
    )

private fun Modifier.tabScrubGesture(
    barWidthProvider: () -> Float,
    onScrubbingChanged: (Boolean) -> Unit,
    onTabResolved: (AppNavigationTab) -> Unit
): Modifier = pointerInput(Unit) {
    detectHorizontalDragGestures(
        onDragStart = { startOffset ->
            onScrubbingChanged(true)
            resolveNavigationTab(startOffset.x, barWidthProvider())?.let(onTabResolved)
        },
        onHorizontalDrag = { change, _ ->
            change.consume()
            resolveNavigationTab(change.position.x, barWidthProvider())?.let(onTabResolved)
        },
        onDragEnd = { onScrubbingChanged(false) },
        onDragCancel = { onScrubbingChanged(false) }
    )
}

@Composable
private fun ActiveSelectionPill(
    slotWidth: Dp,
    selectedIndex: Int,
    isScrubbingTabs: Boolean,
    modifier: Modifier = Modifier
) {
    val indicatorOffset by animateDpAsState(
        targetValue = slotWidth * selectedIndex,
        animationSpec = bouncySpringSpec(),
        label = "activeTabIndicatorOffset"
    )
    val targetScale = if (isScrubbingTabs) FloatingBottomBarMetrics.ActivePillScaleWhileDragging else 1f
    val indicatorScale by animateFloatAsState(
        targetValue = targetScale,
        animationSpec = bouncySpringSpec(),
        label = "activeTabIndicatorScale"
    )

    Box(modifier = modifier) {
        Box(
            modifier = Modifier
                .offset(x = indicatorOffset)
                .width(slotWidth)
                .fillMaxHeight()
                .graphicsLayer {
                    scaleX = indicatorScale
                    scaleY = indicatorScale
                }
                .clip(CircleShape)
                .background(FloatingBottomBarMetrics.ActivePillFill)
                .border(
                    width = FloatingBottomBarMetrics.GlassBorderWidth,
                    brush = FloatingBottomBarMetrics.ActivePillSpecularBorder,
                    shape = CircleShape
                )
        )
    }
}

@Composable
private fun NavigationTabItem(
    tab: AppNavigationTab,
    isSelected: Boolean,
    onSelect: () -> Unit,
    modifier: Modifier = Modifier
) {
    val targetColor = if (isSelected) AirShipColors.TextPrimary else AirShipColors.TextSecondary
    val contentColor by animateColorAsState(targetValue = targetColor, label = "tabContentColor")
    val interactionSource = remember { MutableInteractionSource() }

    Column(
        modifier = modifier
            .clip(CircleShape)
            .clickable(interactionSource = interactionSource, indication = null, onClick = onSelect)
            .padding(vertical = FloatingBottomBarMetrics.TabVerticalPadding),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(FloatingBottomBarMetrics.IconLabelSpacing)
    ) {
        Icon(
            imageVector = tab.icon,
            contentDescription = tab.title,
            tint = contentColor,
            modifier = Modifier.size(FloatingBottomBarMetrics.IconSize)
        )
        Text(
            text = tab.title,
            color = contentColor,
            fontSize = 11.sp,
            fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium
        )
    }
}

@Composable
private fun FloatingBottomBarTrack(
    currentTab: AppNavigationTab,
    isScrubbingTabs: Boolean,
    onTabSelected: (AppNavigationTab) -> Unit
) {
    val density = LocalDensity.current
    var innerWidthPx by remember { mutableIntStateOf(0) }

    Box(modifier = Modifier.fillMaxWidth().onSizeChanged { innerWidthPx = it.width }) {
        if (innerWidthPx > 0) {
            val slotWidth = with(density) { (innerWidthPx / AppNavigationTab.entries.size).toDp() }
            ActiveSelectionPill(
                slotWidth = slotWidth,
                selectedIndex = currentTab.ordinal,
                isScrubbingTabs = isScrubbingTabs,
                modifier = Modifier.matchParentSize()
            )
        }
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            AppNavigationTab.entries.forEach { tab ->
                NavigationTabItem(
                    tab = tab,
                    isSelected = currentTab == tab,
                    onSelect = { onTabSelected(tab) },
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

@Composable
fun FloatingBottomBar(
    currentTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val hapticFeedback = LocalHapticFeedback.current
    val latestCurrentTab by rememberUpdatedState(currentTab)
    val latestOnTabSelected by rememberUpdatedState(onTabSelected)
    var barWidthPx by remember { mutableFloatStateOf(0f) }
    var isScrubbingTabs by remember { mutableStateOf(false) }

    val selectTabIfChanged: (AppNavigationTab) -> Unit = { targetTab ->
        if (targetTab != latestCurrentTab) {
            hapticFeedback.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            latestOnTabSelected(targetTab)
        }
    }

    Box(
        modifier = modifier
            .widthIn(max = FloatingBottomBarMetrics.MaxBarWidth)
            .fillMaxWidth()
            .glassCapsuleSurface()
            .onSizeChanged { barWidthPx = it.width.toFloat() }
            .tabScrubGesture(
                barWidthProvider = { barWidthPx },
                onScrubbingChanged = { isScrubbingTabs = it },
                onTabResolved = selectTabIfChanged
            )
            .padding(FloatingBottomBarMetrics.BarInnerPadding)
    ) {
        FloatingBottomBarTrack(
            currentTab = currentTab,
            isScrubbingTabs = isScrubbingTabs,
            onTabSelected = selectTabIfChanged
        )
    }
}
