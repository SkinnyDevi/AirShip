package com.airship.features.trustlist

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.AccountCircle
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Badge
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Group
import androidx.compose.material.icons.rounded.PersonAdd
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Security
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.onSizeChanged
import androidx.annotation.StringRes
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.PI
import kotlin.math.sin
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.formattedPeerSubtitle
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AirShipSnackbarHost
import com.airship.designsystem.AirShipSnackbarTone
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.PeerEmojiAvatar
import com.airship.designsystem.airShipGlassSurface
import com.airship.designsystem.showAirShipSnackbar
import com.skdvcsm.airship.R
import kotlinx.coroutines.launch

private object TrustListMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 16.dp
    val SearchBarSpacing = 10.dp
    val AddButtonSize = 44.dp
    val AddButtonIconSize = 18.dp
    val DrawerSpacing = 12.dp
    val DrawerPadding = 16.dp
    val DrawerButtonVerticalPadding = 10.dp
    val PeerRowSpacing = 12.dp
    val PeerRowVerticalPadding = 10.dp
    val PeerAvatarSize = 32.dp
    val RowActionButtonSize = 38.dp
    val TrustIconSize = 22.dp
    const val CompactNearbyContainerWidthDp = 430f
    const val CompactNearbyFontScaleThreshold = 1.15f
}

fun shouldUseCompactNearbyBadge(
    containerWidthDp: Float,
    fontScale: Float
): Boolean {
    if (fontScale >= TrustListMetrics.CompactNearbyFontScaleThreshold) return true
    if (containerWidthDp <= 0f) return false
    return containerWidthDp < TrustListMetrics.CompactNearbyContainerWidthDp
}

private data class HeartParticleSpec(
    val horizontalOffsetPx: Float,
    val riseDistancePx: Float,
    val iconSize: Dp
)

private val HeartBurstParticles = listOf(
    HeartParticleSpec(horizontalOffsetPx = -26f, riseDistancePx = 46f, iconSize = 12.dp),
    HeartParticleSpec(horizontalOffsetPx = -10f, riseDistancePx = 58f, iconSize = 14.dp),
    HeartParticleSpec(horizontalOffsetPx = 12f, riseDistancePx = 54f, iconSize = 13.dp),
    HeartParticleSpec(horizontalOffsetPx = 28f, riseDistancePx = 42f, iconSize = 11.dp)
)

@Composable
private fun SearchAndAddBar(
    searchQuery: String,
    isExpanded: Boolean,
    onSearchQueryChanged: (String) -> Unit,
    onToggleDrawer: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TrustListMetrics.SearchBarSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        TextField(
            value = searchQuery,
            onValueChange = onSearchQueryChanged,
            singleLine = true,
            placeholder = { Text(stringResource(R.string.airship_search_by_user_name_id), color = AirShipColors.TextSecondary) },
            leadingIcon = {
                Icon(Icons.Rounded.Search, contentDescription = stringResource(R.string.airship_search), tint = AirShipColors.TextSecondary)
            },
            modifier = Modifier.weight(1f).airShipGlassSurface(shape = CircleShape, shadowElevation = 8.dp),
            colors = TextFieldDefaults.colors(
                focusedContainerColor = Color.Transparent,
                unfocusedContainerColor = Color.Transparent,
                focusedIndicatorColor = Color.Transparent,
                unfocusedIndicatorColor = Color.Transparent,
                focusedTextColor = AirShipColors.TextPrimary,
                unfocusedTextColor = AirShipColors.TextPrimary
            )
        )
        IconButton(
            onClick = onToggleDrawer,
            modifier = Modifier
                .size(TrustListMetrics.AddButtonSize)
                .clip(CircleShape)
                .background(AirShipColors.AccentCyan)
        ) {
            Icon(
                imageVector = if (isExpanded) Icons.Rounded.Close else Icons.Rounded.Add,
                contentDescription = stringResource(R.string.airship_add_user),
                tint = AirShipColors.OnAccentForeground,
                modifier = Modifier.size(TrustListMetrics.AddButtonIconSize)
            )
        }
    }
}

@Composable
private fun AddUserDrawer(
    userIdInput: String,
    onUserIdChanged: (String) -> Unit,
    onSubmit: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
            .padding(TrustListMetrics.DrawerPadding),
        verticalArrangement = Arrangement.spacedBy(TrustListMetrics.DrawerSpacing)
    ) {
        OutlinedTextField(
            value = userIdInput,
            onValueChange = onUserIdChanged,
            label = { Text(stringResource(R.string.airship_remote_user_name_id)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Button(
            onClick = onSubmit,
            modifier = Modifier.fillMaxWidth(),
            contentPadding = PaddingValues(vertical = TrustListMetrics.DrawerButtonVerticalPadding),
            colors = ButtonDefaults.buttonColors(
                containerColor = AirShipColors.AccentCyan,
                contentColor = AirShipColors.OnAccentForeground
            ),
            shape = CircleShape
        ) {
            Text(text = stringResource(R.string.airship_add_user), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun SocialFilterChipsRow(
    selectedFilter: SocialFilterTab,
    onSelectFilter: (SocialFilterTab) -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        SocialFilterTab.entries.forEach { tab ->
            val isSelected = tab == selectedFilter
            val icon = when (tab) {
                SocialFilterTab.All -> Icons.Rounded.Group
                SocialFilterTab.Trusted -> Icons.Rounded.Favorite
                SocialFilterTab.Nearby -> Icons.Rounded.Wifi
            }
            val tabTitle = stringResource(tab.titleRes)
            FilterChip(
                selected = isSelected,
                onClick = { onSelectFilter(tab) },
                shape = CircleShape,
                leadingIcon = {
                    Icon(
                        imageVector = icon,
                        contentDescription = tabTitle,
                        modifier = Modifier.size(16.dp)
                    )
                },
                label = {
                    Text(text = tabTitle, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                },
                colors = FilterChipDefaults.filterChipColors(
                    containerColor = AirShipColors.SecondaryCardBackground,
                    labelColor = AirShipColors.TextPrimary,
                    iconColor = AirShipColors.TextSecondary,
                    selectedContainerColor = AirShipColors.AccentCyan,
                    selectedLabelColor = AirShipColors.OnAccentForeground,
                    selectedLeadingIconColor = AirShipColors.OnAccentForeground
                ),
                border = FilterChipDefaults.filterChipBorder(
                    enabled = true,
                    selected = isSelected,
                    borderColor = AirShipColors.CardBorder,
                    selectedBorderColor = AirShipColors.AccentCyan
                )
            )
        }
    }
}

@Composable
private fun NearbyPeerBadge(isCompact: Boolean = false) {
    Surface(
        shape = CircleShape,
        color = AirShipColors.AccentCyan.copy(alpha = 0.14f)
    ) {
        Row(
            modifier = Modifier.padding(
                horizontal = if (isCompact) 6.dp else 9.dp,
                vertical = if (isCompact) 6.dp else 5.dp
            ),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = Icons.Rounded.Wifi,
                contentDescription = stringResource(R.string.airship_nearby_user),
                tint = AirShipColors.AccentCyan,
                modifier = Modifier.size(13.dp)
            )
            if (!isCompact) {
                Text(
                    text = stringResource(R.string.airship_nearby),
                    color = AirShipColors.AccentCyan,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun HeartBurstParticle(
    spec: HeartParticleSpec,
    progress: Float
) {
    val alpha = (1f - progress).coerceIn(0f, 1f)
    val scale = 0.6f + 0.5f * sin(progress * PI).toFloat()
    Icon(
        imageVector = Icons.Rounded.Favorite,
        contentDescription = null,
        tint = AirShipColors.AccentHeart,
        modifier = Modifier
            .size(spec.iconSize)
            .graphicsLayer {
                translationX = spec.horizontalOffsetPx * progress
                translationY = -spec.riseDistancePx * progress
                scaleX = scale
                scaleY = scale
                this.alpha = alpha
            }
    )
}

@Composable
private fun HeartBurstToggleButton(
    isTrusted: Boolean,
    onToggleTrust: () -> Unit
) {
    val hapticFeedback = LocalHapticFeedback.current
    val burstProgress = remember { Animatable(1f) }
    var previousTrustedState by remember { mutableStateOf(isTrusted) }

    LaunchedEffect(isTrusted) {
        if (isTrusted && !previousTrustedState) {
            burstProgress.snapTo(0f)
            burstProgress.animateTo(1f, animationSpec = tween(durationMillis = 650, easing = FastOutSlowInEasing))
        }
        previousTrustedState = isTrusted
    }

    val iconScale = if (burstProgress.value < 1f) {
        1f + 0.35f * sin(burstProgress.value * PI).toFloat()
    } else {
        1f
    }

    Box(contentAlignment = Alignment.Center) {
        if (burstProgress.value < 1f) {
            HeartBurstParticles.forEach { particleSpec ->
                HeartBurstParticle(spec = particleSpec, progress = burstProgress.value)
            }
        }
        IconButton(
            onClick = {
                hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                onToggleTrust()
            },
            modifier = Modifier.size(TrustListMetrics.RowActionButtonSize)
        ) {
            Icon(
                imageVector = if (isTrusted) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                contentDescription = stringResource(R.string.airship_trust_toggle),
                tint = if (isTrusted) AirShipColors.AccentHeart else AirShipColors.TextSecondary,
                modifier = Modifier
                    .size(TrustListMetrics.TrustIconSize)
                    .graphicsLayer {
                        scaleX = iconScale
                        scaleY = iconScale
                    }
            )
        }
    }
}

@Composable
private fun PeerListRow(
    peer: PeerBridgeModel,
    useCompactNearbyBadge: Boolean,
    onToggleTrust: (PeerBridgeModel) -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = TrustListMetrics.PeerRowVerticalPadding),
        horizontalArrangement = Arrangement.spacedBy(TrustListMetrics.PeerRowSpacing),
        verticalAlignment = Alignment.CenterVertically
    ) {
        PeerEmojiAvatar(
            emoji = peer.avatarEmoji,
            size = TrustListMetrics.PeerAvatarSize
        )
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = peer.displayAlias,
                color = AirShipColors.TextPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = formattedPeerSubtitle(peer),
                color = AirShipColors.TextSecondary,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (peer.isNearby) {
            NearbyPeerBadge(isCompact = useCompactNearbyBadge)
        }
        HeartBurstToggleButton(
            isTrusted = peer.isTrusted,
            onToggleTrust = { onToggleTrust(peer) }
        )
    }
}

@StringRes
private fun emptySocialMessageRes(selectedFilter: SocialFilterTab): Int = when (selectedFilter) {
    SocialFilterTab.All -> R.string.airship_no_users_yet_pull_down_to_search_nearby_or_tap
    SocialFilterTab.Trusted -> R.string.airship_no_trusted_users_yet_tap_the_heart_on_a_user
    SocialFilterTab.Nearby -> R.string.airship_pull_down_to_search_for_nearby_users
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun PeerList(
    peers: List<PeerBridgeModel>,
    selectedFilter: SocialFilterTab,
    isRefreshing: Boolean,
    onRefresh: () -> Unit,
    onToggleTrust: (PeerBridgeModel) -> Unit,
    modifier: Modifier = Modifier
) {
    val pullToRefreshState = rememberPullToRefreshState()
    val density = LocalDensity.current
    val initialContainerWidthDp = (LocalConfiguration.current.screenWidthDp - 32).coerceAtLeast(0).toFloat()
    var containerWidthDp by remember { mutableStateOf(initialContainerWidthDp) }
    val useCompactNearby = shouldUseCompactNearbyBadge(containerWidthDp, density.fontScale)

    PullToRefreshBox(
        isRefreshing = isRefreshing,
        onRefresh = onRefresh,
        state = pullToRefreshState,
        indicator = {
            PullToRefreshDefaults.Indicator(
                state = pullToRefreshState,
                isRefreshing = isRefreshing,
                containerColor = AirShipColors.SecondaryCardBackground,
                color = AirShipColors.AccentCyan,
                modifier = Modifier.align(Alignment.TopCenter)
            )
        },
        modifier = modifier
            .fillMaxWidth()
            .onSizeChanged { size ->
                containerWidthDp = with(density) { size.width.toDp().value }
            }
            .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
    ) {
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = TrustListMetrics.DrawerPadding, vertical = 8.dp)
        ) {
            if (peers.isEmpty()) {
                item(key = "empty_social_placeholder") {
                    Box(
                        modifier = Modifier.fillParentMaxSize(),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = stringResource(emptySocialMessageRes(selectedFilter)),
                            color = AirShipColors.TextSecondary,
                            fontSize = 14.sp
                        )
                    }
                }
            } else {
                items(peers, key = { it.identifier }) { peer ->
                    PeerListRow(
                        peer = peer,
                        useCompactNearbyBadge = useCompactNearby,
                        onToggleTrust = onToggleTrust,
                        modifier = Modifier.animateItem()
                    )
                }
            }
        }
    }
}

private fun copySocialIdToClipboard(context: Context, socialId: String) {
    val clipboard = context.getSystemService(ClipboardManager::class.java) ?: return
    clipboard.setPrimaryClip(ClipData.newPlainText("AirShip Social ID", socialId))
}

@Composable
private fun LocalSocialIdCard(
    socialId: String,
    isCopied: Boolean,
    onCopy: () -> Unit
) {
    val hapticFeedback = LocalHapticFeedback.current
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = AirShipColors.SecondaryCardBackground,
        tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(38.dp)
                    .clip(CircleShape)
                    .background(AirShipColors.AccentCyan.copy(alpha = 0.14f)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Rounded.Badge,
                    contentDescription = stringResource(R.string.airship_your_social_id),
                    tint = AirShipColors.AccentCyan,
                    modifier = Modifier.size(20.dp)
                )
            }
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    text = stringResource(R.string.airship_your_social_id),
                    color = AirShipColors.TextSecondary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium
                )
                Text(
                    text = socialId,
                    color = AirShipColors.TextPrimary,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            FilledTonalButton(
                onClick = {
                    hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                    onCopy()
                },
                shape = CircleShape,
                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                colors = ButtonDefaults.filledTonalButtonColors(
                    containerColor = AirShipColors.SelectionHighlight,
                    contentColor = if (isCopied) AirShipColors.StatusGreen else AirShipColors.AccentCyan
                )
            ) {
                Icon(
                    imageVector = if (isCopied) Icons.Rounded.Check else Icons.Rounded.ContentCopy,
                    contentDescription = if (isCopied) {
                        stringResource(R.string.airship_copied)
                    } else {
                        stringResource(R.string.airship_copy_social_id)
                    },
                    modifier = Modifier.size(15.dp)
                )
                Spacer(modifier = Modifier.size(5.dp))
                Text(
                    text = if (isCopied) stringResource(R.string.airship_copied) else stringResource(R.string.airship_copy),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun TrustListConfirmationDialog(
    action: TrustListConfirmationAction,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit
) {
    val accentColor = if (action.isDestructive) AirShipColors.DestructiveRed else AirShipColors.AccentCyan
    val headerIcon = when (action) {
        is TrustListConfirmationAction.AddUser -> Icons.Rounded.PersonAdd
        is TrustListConfirmationAction.ToggleTrust ->
            if (action.peer.isTrusted) Icons.Rounded.FavoriteBorder else Icons.Rounded.Favorite
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(28.dp),
        containerColor = AirShipColors.SecondaryCardBackground,
        title = {
            Row(
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = headerIcon,
                    contentDescription = null,
                    tint = accentColor,
                    modifier = Modifier.size(24.dp)
                )
                Text(
                    text = action.title.asString(),
                    color = AirShipColors.TextPrimary,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        text = {
            Text(
                text = action.message.asString(),
                color = AirShipColors.TextSecondary
            )
        },
        confirmButton = {
            TextButton(onClick = onConfirm) {
                Text(
                    text = action.confirmButtonTitle.asString(),
                    color = accentColor,
                    fontWeight = FontWeight.Bold
                )
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(text = stringResource(R.string.airship_cancel), color = AirShipColors.TextSecondary)
            }
        }
    )
}

private fun confirmationFeedbackMessage(context: Context, action: TrustListConfirmationAction): String = when (action) {
    is TrustListConfirmationAction.AddUser -> context.getString(R.string.airship_str_added_to_trusted_list, action.alias)
    is TrustListConfirmationAction.ToggleTrust -> if (action.peer.isTrusted) {
        context.getString(R.string.airship_str_removed_from_trusted_list, action.peer.displayAlias)
    } else {
        context.getString(R.string.airship_str_added_to_trusted_list, action.peer.displayAlias)
    }
}

@Composable
private fun TrustListAuthBenefitRow(
    icon: ImageVector,
    iconTint: Color,
    description: String
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier.size(22.dp),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = iconTint,
                modifier = Modifier.size(18.dp)
            )
        }
        Text(
            text = description,
            color = AirShipColors.TextPrimary,
            fontSize = 13.sp
        )
    }
}

@Composable
private fun TrustListAuthGateCard(
    onRequestSignIn: () -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier.fillMaxWidth(),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .airShipGlassSurface(shape = RoundedCornerShape(AirShipDimens.CardCornerRadius))
                .padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Security,
                    contentDescription = stringResource(R.string.airship_sign_in_required),
                    tint = AirShipColors.AccentCyan,
                    modifier = Modifier.size(42.dp)
                )
                Text(
                    text = stringResource(R.string.airship_sign_in_to_use_trust_list),
                    color = AirShipColors.TextPrimary,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center
                )
                Text(
                    text = stringResource(R.string.airship_offline_lan_guest_mode_description),
                    color = AirShipColors.TextSecondary,
                    fontSize = 14.sp,
                    textAlign = TextAlign.Center
                )
            }
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                TrustListAuthBenefitRow(
                    icon = Icons.Rounded.Favorite,
                    iconTint = AirShipColors.AccentHeart,
                    description = stringResource(R.string.airship_benefit_auto_download_trusted_peers)
                )
                TrustListAuthBenefitRow(
                    icon = Icons.Rounded.Cloud,
                    iconTint = AirShipColors.AccentCyan,
                    description = stringResource(R.string.airship_benefit_sync_trust_list_devices)
                )
            }
            Button(
                onClick = onRequestSignIn,
                modifier = Modifier.fillMaxWidth(),
                shape = CircleShape,
                contentPadding = PaddingValues(vertical = 12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = AirShipColors.AccentCyan,
                    contentColor = AirShipColors.OnAccentForeground
                )
            ) {
                Text(
                    text = stringResource(R.string.airship_sign_in_or_create_account),
                    fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
fun TrustListScreen(
    viewModel: TrustListViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    onRequestSignIn: () -> Unit = {},
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()
    val context = LocalContext.current
    val snackbarHostState = remember { SnackbarHostState() }
    val coroutineScope = rememberCoroutineScope()
    var isSocialIdCopied by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        viewModel.loadPeers()
    }

    LaunchedEffect(uiState.errorMessage) {
        val error = uiState.errorMessage ?: return@LaunchedEffect
        snackbarHostState.showAirShipSnackbar(
            message = error.asString(context),
            tone = AirShipSnackbarTone.Error,
            duration = SnackbarDuration.Long
        )
        viewModel.consumeError()
    }

    val pendingConfirmation = uiState.pendingConfirmation
    if (pendingConfirmation != null) {
        TrustListConfirmationDialog(
            action = pendingConfirmation,
            onConfirm = {
                val confirmedAction = pendingConfirmation
                val feedback = confirmationFeedbackMessage(context, confirmedAction)
                viewModel.confirmPendingAction()
                coroutineScope.launch {
                    val result = snackbarHostState.showAirShipSnackbar(
                        message = feedback,
                        tone = AirShipSnackbarTone.Success,
                        actionLabel = context.getString(R.string.airship_undo),
                        duration = SnackbarDuration.Long
                    )
                    if (result == SnackbarResult.ActionPerformed) {
                        viewModel.undoConfirmedAction(confirmedAction)
                        snackbarHostState.showAirShipSnackbar(
                            message = context.getString(R.string.airship_change_undone),
                            tone = AirShipSnackbarTone.Info,
                            duration = SnackbarDuration.Short
                        )
                    }
                }
            },
            onDismiss = viewModel::cancelPendingConfirmation
        )
    }

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(TrustListMetrics.ScreenPadding),
            verticalArrangement = Arrangement.spacedBy(TrustListMetrics.SectionSpacing),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            if (!uiState.isAuthenticated) {
                TrustListAuthGateCard(
                    onRequestSignIn = onRequestSignIn,
                    modifier = Modifier.weight(1f)
                )
            } else {
                if (uiState.localSocialId.isNotBlank()) {
                    LocalSocialIdCard(
                        socialId = uiState.localSocialId,
                        isCopied = isSocialIdCopied,
                        onCopy = {
                            copySocialIdToClipboard(context, uiState.localSocialId)
                            isSocialIdCopied = true
                            coroutineScope.launch {
                                snackbarHostState.showAirShipSnackbar(
                                    message = context.getString(R.string.airship_social_id_copied_to_clipboard),
                                    tone = AirShipSnackbarTone.Success,
                                    duration = SnackbarDuration.Short
                                )
                            }
                        }
                    )
                }
                SearchAndAddBar(
                    searchQuery = uiState.searchQuery,
                    isExpanded = uiState.isAddDrawerExpanded,
                    onSearchQueryChanged = { viewModel.updateSearchQuery(it) },
                    onToggleDrawer = { viewModel.toggleAddDrawer() }
                )
                SocialFilterChipsRow(
                    selectedFilter = uiState.selectedFilter,
                    onSelectFilter = viewModel::selectFilter
                )
                AnimatedVisibility(
                    visible = uiState.isAddDrawerExpanded,
                    enter = expandVertically() + fadeIn(),
                    exit = shrinkVertically() + fadeOut()
                ) {
                    AddUserDrawer(
                        userIdInput = uiState.newUserIdInput,
                        onUserIdChanged = { viewModel.updateNewUserId(it) },
                        onSubmit = { viewModel.requestAddUserConfirmation() }
                    )
                }
                PeerList(
                    peers = uiState.filteredPeers,
                    selectedFilter = uiState.selectedFilter,
                    isRefreshing = uiState.isRefreshingPeers,
                    onRefresh = viewModel::refreshPeers,
                    onToggleTrust = viewModel::requestToggleTrustConfirmation,
                    modifier = Modifier.weight(1f)
                )
            }
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
        AirShipSnackbarHost(
            hostState = snackbarHostState,
            modifier = Modifier.align(Alignment.BottomCenter)
        )
    }
}
