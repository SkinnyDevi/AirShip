package com.airship.features.settings

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.ManageAccounts
import androidx.compose.material.icons.rounded.VerifiedUser
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipSnackbarHost
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.FloatingBottomBar
import com.airship.designsystem.showAirShipSnackbar
import com.skdvcsm.airship.R

private object SettingsScreenMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 18.dp
    val TitleFontSize = 24.sp
}

@Composable
private fun SettingsListRow(
    title: String,
    subtitle: String,
    icon: ImageVector,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(40.dp)
                .clip(CircleShape)
                .background(AirShipColors.AccentCyan.copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = icon,
                contentDescription = title,
                tint = AirShipColors.AccentCyan,
                modifier = Modifier.size(21.dp)
            )
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(text = title, color = AirShipColors.TextPrimary, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(text = subtitle, color = AirShipColors.TextSecondary, fontSize = 12.sp)
        }
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
            contentDescription = null,
            tint = AirShipColors.TextSecondary
        )
    }
}

@Composable
private fun SettingsRootContent(
    uiState: SettingsUiState,
    onOpenEmojiPicker: () -> Unit,
    onOpenUserSettings: () -> Unit,
    onOpenPermissions: () -> Unit,
    onSelectAppearanceMode: (AppearanceMode) -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth().verticalScroll(rememberScrollState()),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(20.dp)
    ) {
        Text(
            text = stringResource(R.string.tab_settings),
            color = AirShipColors.TextPrimary,
            fontSize = SettingsScreenMetrics.TitleFontSize,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp)
        )
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            ProfileEmojiAvatar(emoji = uiState.profile.avatarEmoji, onTapAvatar = onOpenEmojiPicker)
            Text(
                text = uiState.profile.username,
                color = AirShipColors.TextPrimary,
                fontSize = 19.sp,
                fontWeight = FontWeight.SemiBold
            )
        }
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = AirShipColors.SecondaryCardBackground,
            tonalElevation = 0.dp,
            shadowElevation = 2.dp,
            border = BorderStroke(1.dp, AirShipColors.CardBorder),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                SettingsListRow(
                    title = stringResource(R.string.airship_user_settings),
                    subtitle = stringResource(R.string.airship_username_device_name_local_identity),
                    icon = Icons.Rounded.ManageAccounts,
                    onClick = onOpenUserSettings
                )
                HorizontalDivider(
                    color = AirShipColors.TextSecondary.copy(alpha = 0.14f),
                    modifier = Modifier.padding(horizontal = 16.dp)
                )
                SettingsListRow(
                    title = stringResource(R.string.airship_permissions),
                    subtitle = stringResource(R.string.airship_camera_files_local_network_language),
                    icon = Icons.Rounded.VerifiedUser,
                    onClick = onOpenPermissions
                )
            }
        }
        AppearanceSegmentedCard(
            selectedMode = uiState.appearanceMode,
            onSelectMode = onSelectAppearanceMode
        )
        Spacer(modifier = Modifier.weight(1f))
        Text(
            text = uiState.appVersionDescription,
            color = AirShipColors.TextSecondary,
            fontSize = 12.sp,
            modifier = Modifier.padding(bottom = 4.dp)
        )
    }
}

@Composable
fun SettingsScreen(
    viewModel: SettingsViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    onRequestSignIn: () -> Unit = {},
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()
    val context = LocalContext.current
    val snackbarHostState = remember { SnackbarHostState() }
    var isEmojiPickerVisible by remember { mutableStateOf(false) }

    BackHandler(enabled = uiState.destination != SettingsDestination.Root) {
        viewModel.navigateBack()
    }

    LaunchedEffect(Unit) {
        viewModel.startObservingNetworkStatus()
        viewModel.refreshPermissions()
    }

    LaunchedEffect(uiState.feedbackMessage, uiState.undoAction) {
        val message = uiState.feedbackMessage ?: return@LaunchedEffect
        val pendingUndo = uiState.undoAction
        val result = snackbarHostState.showAirShipSnackbar(
            message = message.asString(context),
            tone = uiState.feedbackTone,
            actionLabel = if (pendingUndo != null) context.getString(R.string.airship_undo) else null,
            duration = if (pendingUndo != null) SnackbarDuration.Long else SnackbarDuration.Short
        )
        viewModel.consumeFeedback()
        if (result == SnackbarResult.ActionPerformed && pendingUndo != null) {
            viewModel.undoLastChange(pendingUndo)
        }
    }

    if (isEmojiPickerVisible) {
        EmojiAvatarPickerSheet(
            currentEmoji = uiState.profile.avatarEmoji,
            onSelectEmoji = viewModel::selectAvatarEmoji,
            onDismiss = { isEmojiPickerVisible = false }
        )
    }

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(SettingsScreenMetrics.ScreenPadding),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(SettingsScreenMetrics.SectionSpacing)
        ) {
            AnimatedContent(
                targetState = uiState.destination,
                transitionSpec = {
                    val isNavigatingDeeper = targetState.ordinal > initialState.ordinal
                    if (isNavigatingDeeper) {
                        (slideInHorizontally { it } + fadeIn())
                            .togetherWith(slideOutHorizontally { -it / 4 } + fadeOut())
                    } else {
                        (slideInHorizontally { -it / 4 } + fadeIn())
                            .togetherWith(slideOutHorizontally { it } + fadeOut())
                    }
                },
                label = "settingsNavigation",
                modifier = Modifier.weight(1f).fillMaxWidth()
            ) { destination ->
                when (destination) {
                    SettingsDestination.Root -> SettingsRootContent(
                        uiState = uiState,
                        onOpenEmojiPicker = { isEmojiPickerVisible = true },
                        onOpenUserSettings = { viewModel.navigateTo(SettingsDestination.UserSettings) },
                        onOpenPermissions = { viewModel.navigateTo(SettingsDestination.Permissions) },
                        onSelectAppearanceMode = viewModel::selectAppearanceMode
                    )
                    SettingsDestination.UserSettings -> UserSettingsSubScreen(
                        uiState = uiState,
                        onBack = viewModel::navigateBack,
                        onOpenEmojiPicker = { isEmojiPickerVisible = true },
                        onSaveUsername = viewModel::updateUsername,
                        onSaveDeviceName = viewModel::updateDeviceName,
                        onDeleteAccount = viewModel::deleteLocalAccount,
                        onRequestSignIn = onRequestSignIn,
                        onSignOut = viewModel::signOut,
                        onChangePassword = viewModel::changePassword,
                        onSendPasswordResetEmail = viewModel::sendPasswordResetEmail,
                        onDeleteCloudAccount = viewModel::deleteCloudAccount
                    )
                    SettingsDestination.Permissions -> PermissionsSubScreen(
                        uiState = uiState,
                        onBack = viewModel::navigateBack,
                        onRefreshPermissions = viewModel::refreshPermissions,
                        onOpenLocalNetworkDetail = { viewModel.navigateTo(SettingsDestination.LocalNetworkDiscovery) }
                    )
                    SettingsDestination.LocalNetworkDiscovery -> LocalNetworkDiscoverySubScreen(
                        uiState = uiState,
                        onBack = viewModel::navigateBack,
                        onRestartNetwork = viewModel::restartLocalNetwork,
                        onResetCertificate = viewModel::resetCertificate
                    )
                }
            }
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
        AirShipSnackbarHost(
            hostState = snackbarHostState,
            modifier = Modifier.align(Alignment.BottomCenter)
        )
    }
}
