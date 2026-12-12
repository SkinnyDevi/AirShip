package com.airship.designsystem

import androidx.annotation.StringRes
import androidx.compose.ui.res.stringResource
import com.skdvcsm.airship.R
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

enum class TransferModeOption(@param:StringRes val titleRes: Int) {
    Send(R.string.mode_send),
    Receive(R.string.mode_receive)
}

private object SegmentedToggleMetrics {
    val BarInnerPadding = 6.dp
    val ButtonRowSpacing = 6.dp
    val ButtonHorizontalPadding = 16.dp
    val ButtonVerticalPadding = 12.dp
    val LabelFontSize = 16.sp
}

@Composable
private fun ActiveSegmentPill(
    slotWidth: Dp,
    selectedIndex: Int,
    modifier: Modifier = Modifier
) {
    val indicatorOffset by animateDpAsState(
        targetValue = (slotWidth + SegmentedToggleMetrics.ButtonRowSpacing) * selectedIndex,
        animationSpec = spring(
            dampingRatio = Spring.DampingRatioLowBouncy,
            stiffness = Spring.StiffnessMediumLow
        ),
        label = "segmentedToggleOffset"
    )

    Box(modifier = modifier) {
        Box(
            modifier = Modifier
                .offset(x = indicatorOffset)
                .width(slotWidth)
                .fillMaxHeight()
                .clip(CircleShape)
                .background(AirShipColors.ActivePillFill)
                .border(
                    width = AirShipDimens.GlassBorderWidth,
                    brush = AirShipColors.ActivePillSpecularBorder,
                    shape = CircleShape
                )
        )
    }
}

@Composable
private fun SegmentOptionButton(
    option: TransferModeOption,
    isSelected: Boolean,
    onSelect: () -> Unit,
    modifier: Modifier = Modifier
) {
    val textColor by animateColorAsState(
        targetValue = if (isSelected) AirShipColors.TextPrimary else AirShipColors.TextSecondary,
        label = "segmentedOptionColor"
    )
    val interactionSource = remember { MutableInteractionSource() }

    Box(
        modifier = modifier
            .clip(CircleShape)
            .clickable(interactionSource = interactionSource, indication = null, onClick = onSelect)
            .padding(
                horizontal = SegmentedToggleMetrics.ButtonHorizontalPadding,
                vertical = SegmentedToggleMetrics.ButtonVerticalPadding
            ),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = stringResource(option.titleRes),
            color = textColor,
            fontSize = SegmentedToggleMetrics.LabelFontSize,
            fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium
        )
    }
}

@Composable
fun SegmentedToggle(
    selectedOption: TransferModeOption,
    onOptionSelected: (TransferModeOption) -> Unit,
    modifier: Modifier = Modifier
) {
    val density = LocalDensity.current
    var innerWidthPx by remember { mutableIntStateOf(0) }
    val optionCount = TransferModeOption.entries.size

    Box(
        modifier = modifier
            .fillMaxWidth()
            .airShipGlassSurface(shape = CircleShape)
            .padding(SegmentedToggleMetrics.BarInnerPadding)
    ) {
        Box(modifier = Modifier.fillMaxWidth().onSizeChanged { innerWidthPx = it.width }) {
            if (innerWidthPx > 0) {
                val totalSpacing = SegmentedToggleMetrics.ButtonRowSpacing * (optionCount - 1)
                val slotWidth = (with(density) { innerWidthPx.toDp() } - totalSpacing) / optionCount
                ActiveSegmentPill(
                    slotWidth = slotWidth,
                    selectedIndex = selectedOption.ordinal,
                    modifier = Modifier.matchParentSize()
                )
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(SegmentedToggleMetrics.ButtonRowSpacing)
            ) {
                TransferModeOption.entries.forEach { option ->
                    SegmentOptionButton(
                        option = option,
                        isSelected = selectedOption == option,
                        onSelect = { onOptionSelected(option) },
                        modifier = Modifier.weight(1f)
                    )
                }
            }
        }
    }
}
