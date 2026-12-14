package com.airship.designsystem

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.skdvcsm.airship.R
import kotlinx.coroutines.delay

object AirShipFeedbackDefaults {
    const val AutoDismissDelayMs: Long = 2_000L
}

@Composable
fun AirShipFeedbackCard(
    message: String,
    accentColor: Color,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    autoDismissDelayMs: Long = AirShipFeedbackDefaults.AutoDismissDelayMs,
    onDismiss: (() -> Unit)? = null
) {
    val currentOnDismiss by rememberUpdatedState(onDismiss)
    val hasDismissAction = onDismiss != null

    LaunchedEffect(message, hasDismissAction, autoDismissDelayMs) {
        if (!hasDismissAction || autoDismissDelayMs <= 0L) return@LaunchedEffect
        delay(autoDismissDelayMs)
        currentOnDismiss?.invoke()
    }

    Surface(
        shape = RoundedCornerShape(AirShipDimens.CardCornerRadius),
        color = accentColor.copy(alpha = 0.14f),
        border = BorderStroke(1.dp, accentColor.copy(alpha = 0.28f)),
        modifier = modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (icon != null) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = accentColor,
                    modifier = Modifier.size(18.dp)
                )
            }
            Text(
                text = message,
                color = accentColor,
                fontSize = 13.sp,
                modifier = Modifier.weight(1f)
            )
            if (onDismiss != null) {
                TextButton(
                    onClick = onDismiss,
                    contentPadding = PaddingValues(horizontal = 8.dp, vertical = 4.dp)
                ) {
                    Text(
                        text = stringResource(R.string.airship_dismiss),
                        color = AirShipColors.TextSecondary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    }
}
