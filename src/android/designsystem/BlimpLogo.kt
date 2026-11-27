package com.airship.designsystem

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Send
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

private object BlimpLogoMetrics {
    const val GlyphScaleFactor = 0.62f
}

@Composable
fun BlimpLogo(
    size: Dp = 120.dp,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .size(size)
            .airShipGlassSurface(shape = CircleShape),
        contentAlignment = Alignment.Center
    ) {
        Icon(
            imageVector = Icons.Rounded.Send,
            contentDescription = "AirShip Blimp Logo",
            tint = AirShipColors.AccentCyan,
            modifier = Modifier.size(size * BlimpLogoMetrics.GlyphScaleFactor)
        )
    }
}
