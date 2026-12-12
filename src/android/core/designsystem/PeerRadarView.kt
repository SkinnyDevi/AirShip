package com.airship.designsystem

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.resolvedPeerDeviceName
import com.skdvcsm.airship.R
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

// -----------------------------------------------------------------------------
// 1. Constants & Value Types
// -----------------------------------------------------------------------------

data class OrbitalPeerOffset(
    val horizontalDp: Float,
    val verticalDp: Float
)

private object PeerRadarMetrics {
    val CanvasSize = 310.dp
    val CenterLogoSize = 104.dp
    const val InnerRingScale = 0.28f
    const val MiddleRingScale = 0.38f
    const val OuterRingScale = 0.48f
    const val PrimaryOrbitRadiusDp = 112f
    const val SecondaryOrbitRadiusDp = 136f
    const val PrimaryRingCapacity = 6
    val PeerNodeMaxWidth = 88.dp
    val PeerNodeCornerRadius = 14.dp
    val PeerAvatarSize = 30.dp
    val TrustedBadgeSize = 12.dp
    const val CenterGlowAlpha = 0.18f
    const val PulseCycleMillis = 2800
    const val PulseMinRadiusScale = 0.17f
    const val PulseMaxRadiusScale = 0.48f
    const val PulseMaxAlpha = 0.36f
}

// -----------------------------------------------------------------------------
// 2. Pure Geometry, Label & Animation Helpers
// -----------------------------------------------------------------------------

fun radarPeerDisplayLabel(peer: PeerBridgeModel): UiText {
    val trimmedAlias = peer.displayAlias.trim()
    val trimmedIdentifier = peer.identifier.trim()
    val isUnresolvedAlias = trimmedAlias.isEmpty() ||
        trimmedAlias.equals(trimmedIdentifier, ignoreCase = true)
    return if (isUnresolvedAlias) UiText.Resource(R.string.airship_loading) else UiText.Plain(trimmedAlias)
}

fun radarPeerDeviceLabel(peer: PeerBridgeModel): String? {
    val trimmedDeviceName = resolvedPeerDeviceName(peer.deviceName)
    if (trimmedDeviceName.isEmpty()) return null
    val primaryLabel = (radarPeerDisplayLabel(peer) as? UiText.Plain)?.value
    if (primaryLabel != null && trimmedDeviceName.equals(primaryLabel, ignoreCase = true)) return null
    return trimmedDeviceName
}

private fun radialOffset(angleRadians: Double, radiusDp: Float): OrbitalPeerOffset =
    OrbitalPeerOffset(
        horizontalDp = (cos(angleRadians) * radiusDp).toFloat(),
        verticalDp = (sin(angleRadians) * radiusDp).toFloat()
    )

fun orbitalPeerOffset(
    peerIndex: Int,
    totalCount: Int,
    primaryRadiusDp: Float = PeerRadarMetrics.PrimaryOrbitRadiusDp,
    secondaryRadiusDp: Float = PeerRadarMetrics.SecondaryOrbitRadiusDp,
    primaryRingCapacity: Int = PeerRadarMetrics.PrimaryRingCapacity
): OrbitalPeerOffset {
    if (totalCount <= 0 || peerIndex < 0 || peerIndex >= totalCount) {
        return OrbitalPeerOffset(horizontalDp = 0f, verticalDp = 0f)
    }
    val startAngle = -PI / 2.0
    if (totalCount <= primaryRingCapacity) {
        val angle = startAngle + ((2.0 * PI) / totalCount) * peerIndex
        return radialOffset(angle, primaryRadiusDp)
    }
    if (peerIndex < primaryRingCapacity) {
        val angle = startAngle + ((2.0 * PI) / primaryRingCapacity) * peerIndex
        return radialOffset(angle, primaryRadiusDp)
    }
    val overflowCount = totalCount - primaryRingCapacity
    val overflowIndex = peerIndex - primaryRingCapacity
    val overflowStep = (2.0 * PI) / overflowCount
    val angle = startAngle + (overflowStep * 0.5) + (overflowStep * overflowIndex)
    return radialOffset(angle, secondaryRadiusDp)
}

fun sonarPulseProgress(
    elapsedSeconds: Double,
    cycleDuration: Double,
    waveOffset: Double
): Double {
    if (cycleDuration <= 0.0) return 0.0
    val rawPhase = (elapsedSeconds / cycleDuration) + waveOffset
    val wrapped = rawPhase % 1.0
    return if (wrapped < 0.0) wrapped + 1.0 else wrapped
}

// -----------------------------------------------------------------------------
// 3. Sonar Canvas & Orbital Peer Nodes
// -----------------------------------------------------------------------------

private fun DrawScope.drawRadarCenterGlow(minSide: Float, accentCyan: Color) {
    val glowRadius = minSide * PeerRadarMetrics.InnerRingScale
    val glowBrush = Brush.radialGradient(
        colors = listOf(accentCyan.copy(alpha = PeerRadarMetrics.CenterGlowAlpha), Color.Transparent),
        center = center,
        radius = glowRadius
    )
    drawCircle(brush = glowBrush, radius = glowRadius)
}

private fun DrawScope.drawStaticRadarRings(minSide: Float, accentCyan: Color) {
    drawCircle(
        color = accentCyan.copy(alpha = 0.24f),
        radius = minSide * PeerRadarMetrics.InnerRingScale,
        style = Stroke(width = 1.dp.toPx())
    )
    drawCircle(
        color = accentCyan.copy(alpha = 0.16f),
        radius = minSide * PeerRadarMetrics.MiddleRingScale,
        style = Stroke(width = 1.25.dp.toPx())
    )
    drawCircle(
        color = accentCyan.copy(alpha = 0.10f),
        radius = minSide * PeerRadarMetrics.OuterRingScale,
        style = Stroke(width = 1.5.dp.toPx())
    )
}

private fun DrawScope.drawSonarPulseWave(minSide: Float, progress: Float, accentCyan: Color) {
    val scaleSpan = PeerRadarMetrics.PulseMaxRadiusScale - PeerRadarMetrics.PulseMinRadiusScale
    val radiusScale = PeerRadarMetrics.PulseMinRadiusScale + (scaleSpan * progress)
    val waveAlpha = PeerRadarMetrics.PulseMaxAlpha * (1f - progress)
    drawCircle(
        color = accentCyan.copy(alpha = waveAlpha),
        radius = minSide * radiusScale,
        style = Stroke(width = 1.5.dp.toPx())
    )
}

@Composable
private fun RadarSonarCanvas(
    primaryPulse: Float,
    secondaryPulse: Float,
    modifier: Modifier = Modifier
) {
    val accentCyan = AirShipColors.AccentCyan
    Canvas(modifier = modifier.fillMaxSize()) {
        val minSide = size.minDimension
        drawRadarCenterGlow(minSide, accentCyan)
        drawStaticRadarRings(minSide, accentCyan)
        drawSonarPulseWave(minSide, primaryPulse, accentCyan)
        drawSonarPulseWave(minSide, secondaryPulse, accentCyan)
    }
}

@Composable
private fun PeerAvatarWithTrustBadge(peer: PeerBridgeModel, displayLabel: String) {
    Box(contentAlignment = Alignment.TopEnd) {
        PeerEmojiAvatar(
            emoji = peer.avatarEmoji,
            size = PeerRadarMetrics.PeerAvatarSize
        )
        if (peer.isTrusted) {
            Icon(
                imageVector = Icons.Rounded.Favorite,
                contentDescription = stringResource(R.string.airship_trusted_str, displayLabel),
                tint = AirShipColors.AccentHeart,
                modifier = Modifier
                    .offset(x = 2.dp, y = (-2).dp)
                    .size(PeerRadarMetrics.TrustedBadgeSize)
            )
        }
    }
}

@Composable
private fun OrbitalPeerNode(
    peer: PeerBridgeModel,
    offset: OrbitalPeerOffset,
    onPeerSelected: ((PeerBridgeModel) -> Unit)?
) {
    val displayLabel = radarPeerDisplayLabel(peer).asString()
    val deviceLabel = radarPeerDeviceLabel(peer)
    val accessibilityParts = buildList {
        add(displayLabel)
        if (deviceLabel != null) add(deviceLabel)
        if (peer.isTrusted) add("trusted")
    }
    val accessibilityText = accessibilityParts.joinToString(", ")
    val animatedOffsetX by animateDpAsState(
        targetValue = offset.horizontalDp.dp,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessLow),
        label = "peerOffsetX"
    )
    val animatedOffsetY by animateDpAsState(
        targetValue = offset.verticalDp.dp,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessLow),
        label = "peerOffsetY"
    )
    val entryProgress = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        entryProgress.animateTo(
            targetValue = 1f,
            animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessLow)
        )
    }
    val hapticFeedback = LocalHapticFeedback.current
    val interactiveModifier = if (onPeerSelected != null) {
        Modifier.clickable {
            hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
            onPeerSelected(peer)
        }
    } else {
        Modifier
    }

    Column(
        modifier = Modifier
            .offset(x = animatedOffsetX, y = animatedOffsetY)
            .graphicsLayer {
                val scale = 0.75f + (0.25f * entryProgress.value)
                scaleX = scale
                scaleY = scale
                alpha = entryProgress.value
            }
            .widthIn(max = PeerRadarMetrics.PeerNodeMaxWidth)
            .airShipGlassSurface(
                shape = RoundedCornerShape(PeerRadarMetrics.PeerNodeCornerRadius),
                shadowElevation = 8.dp
            )
            .then(interactiveModifier)
            .semantics(mergeDescendants = true) { contentDescription = accessibilityText }
            .padding(horizontal = 8.dp, vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        PeerAvatarWithTrustBadge(peer = peer, displayLabel = displayLabel)
        Text(
            text = displayLabel,
            color = AirShipColors.TextPrimary,
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        if (deviceLabel != null) {
            Text(
                text = deviceLabel,
                color = AirShipColors.TextSecondary,
                fontSize = 9.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

// -----------------------------------------------------------------------------
// 4. Composite Sonar Radar View
// -----------------------------------------------------------------------------

@Composable
fun PeerRadarView(
    nearbyPeers: List<PeerBridgeModel>,
    modifier: Modifier = Modifier,
    onPeerSelected: ((PeerBridgeModel) -> Unit)? = null
) {
    val transition = rememberInfiniteTransition(label = "peerRadarPulse")
    val primaryPulse by transition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = PeerRadarMetrics.PulseCycleMillis, easing = LinearEasing),
            repeatMode = RepeatMode.Restart
        ),
        label = "primarySonarWave"
    )
    val secondaryPulse = (primaryPulse + 0.5f) % 1f

    Box(
        modifier = modifier.size(PeerRadarMetrics.CanvasSize),
        contentAlignment = Alignment.Center
    ) {
        RadarSonarCanvas(primaryPulse = primaryPulse, secondaryPulse = secondaryPulse)
        BlimpLogo(size = PeerRadarMetrics.CenterLogoSize)
        nearbyPeers.forEachIndexed { index, peer ->
            key(peer.identifier) {
                val offset = orbitalPeerOffset(peerIndex = index, totalCount = nearbyPeers.size)
                OrbitalPeerNode(peer = peer, offset = offset, onPeerSelected = onPeerSelected)
            }
        }
    }
}

