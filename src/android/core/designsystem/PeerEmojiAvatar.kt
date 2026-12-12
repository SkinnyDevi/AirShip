package com.airship.designsystem

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.resolvedPeerAvatarEmoji

@Composable
fun PeerEmojiAvatar(
    emoji: String?,
    size: Dp = 36.dp,
    modifier: Modifier = Modifier
) {
    val normalizedEmoji = resolvedPeerAvatarEmoji(emoji)
    val fontSizeSp = (size.value * 0.54f).coerceIn(14f, 44f).sp
    Surface(
        modifier = modifier.size(size),
        shape = CircleShape,
        color = AirShipColors.AccentCyan.copy(alpha = 0.14f),
        border = BorderStroke(1.dp, AirShipColors.AccentCyan.copy(alpha = 0.35f)),
        tonalElevation = 0.dp
    ) {
        Box(contentAlignment = Alignment.Center) {
            Text(text = normalizedEmoji, fontSize = fontSizeSp)
        }
    }
}
