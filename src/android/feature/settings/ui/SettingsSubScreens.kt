package com.airship.features.settings

import android.app.DownloadManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.CameraAlt
import androidx.compose.material.icons.rounded.Contrast
import androidx.compose.material.icons.rounded.DarkMode
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.FolderOpen
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.LightMode
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Wifi
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalAutofillManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.TransferProtocolConstants
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.airShipGlassSurface
import com.airship.features.auth.AuthSessionState
import com.airship.features.auth.AuthValidation
import com.airship.features.auth.PasswordRequirementsChecklist
import com.airship.features.auth.SecurePasswordTextField
import com.skdvcsm.airship.R
import java.io.File

// -----------------------------------------------------------------------------
// 1. Shared Material 3 Settings Components
// -----------------------------------------------------------------------------

@Composable
internal fun ProfileEmojiAvatar(
    emoji: String,
    onTapAvatar: () -> Unit,
    modifier: Modifier = Modifier
) {
    val hapticFeedback = LocalHapticFeedback.current
    Box(modifier = modifier, contentAlignment = Alignment.BottomEnd) {
        Box(
            modifier = Modifier
                .size(88.dp)
                .airShipGlassSurface(shape = CircleShape, shadowElevation = 8.dp)
                .clickable {
                    hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                    onTapAvatar()
                },
            contentAlignment = Alignment.Center
        ) {
            Text(text = emoji, fontSize = 42.sp)
        }
        Surface(
            shape = CircleShape,
            color = AirShipColors.AccentCyan,
            shadowElevation = 4.dp,
            modifier = Modifier.size(28.dp)
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(
                    imageVector = Icons.Rounded.Edit,
                    contentDescription = stringResource(R.string.airship_change_avatar),
                    tint = AirShipColors.OnAccentForeground,
                    modifier = Modifier.size(15.dp)
                )
            }
        }
    }
}

@Composable
internal fun SubScreenTopBar(
    title: String,
    onBack: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        IconButton(onClick = onBack) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
                contentDescription = stringResource(R.string.airship_back),
                tint = AirShipColors.TextPrimary
            )
        }
        Text(
            text = title,
            color = AirShipColors.TextPrimary,
            fontSize = 20.sp,
            fontWeight = FontWeight.Bold
        )
    }
}

private fun appearanceModeIcon(mode: AppearanceMode): ImageVector = when (mode) {
    AppearanceMode.Auto -> Icons.Rounded.Contrast
    AppearanceMode.Light -> Icons.Rounded.LightMode
    AppearanceMode.Dark -> Icons.Rounded.DarkMode
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AppearanceSegmentedCard(
    selectedMode: AppearanceMode,
    onSelectMode: (AppearanceMode) -> Unit
) {
    val hapticFeedback = LocalHapticFeedback.current
    val modes = AppearanceMode.entries

    Surface(
        shape = RoundedCornerShape(20.dp),
        color = AirShipColors.SecondaryCardBackground,
        tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                text = stringResource(R.string.airship_appearance),
                color = AirShipColors.TextPrimary,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold
            )
            SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                modes.forEachIndexed { index, mode ->
                    val isSelected = mode == selectedMode
                    val modeTitle = stringResource(mode.titleRes)
                    SegmentedButton(
                        selected = isSelected,
                        onClick = {
                            hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                            onSelectMode(mode)
                        },
                        shape = SegmentedButtonDefaults.itemShape(index = index, count = modes.size),
                        colors = SegmentedButtonDefaults.colors(
                            activeContainerColor = AirShipColors.AccentCyan,
                            activeContentColor = AirShipColors.OnAccentForeground,
                            inactiveContainerColor = Color.Transparent,
                            inactiveContentColor = AirShipColors.TextPrimary,
                            activeBorderColor = AirShipColors.AccentCyan,
                            inactiveBorderColor = AirShipColors.TextSecondary.copy(alpha = 0.30f)
                        ),
                        icon = {
                            Icon(
                                imageVector = appearanceModeIcon(mode),
                                contentDescription = modeTitle,
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    ) {
                        Text(text = modeTitle, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EmojiAvatarPickerSheet(
    currentEmoji: String,
    onSelectEmoji: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = AirShipColors.PrimaryBackground,
        dragHandle = {
            BottomSheetDefaults.DragHandle(color = AirShipColors.TextSecondary.copy(alpha = 0.4f))
        }
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().navigationBarsPadding().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(
                text = stringResource(R.string.airship_choose_avatar_emoji),
                color = AirShipColors.TextPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.Bold
            )
            LazyVerticalGrid(
                columns = GridCells.Fixed(6),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp)
            ) {
                items(UserAccountDefaults.CuratedAvatarEmojis) { emoji ->
                    val isSelected = emoji == currentEmoji
                    val tileColor = if (isSelected) AirShipColors.AccentCyan.copy(alpha = 0.28f) else AirShipColors.SelectionHighlight
                    Box(
                        modifier = Modifier
                            .size(48.dp)
                            .clip(CircleShape)
                            .background(tileColor)
                            .clickable {
                                onSelectEmoji(emoji)
                                onDismiss()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(text = emoji, fontSize = 24.sp)
                    }
                }
            }
        }
    }
}

// -----------------------------------------------------------------------------
// 2. User Settings Sub-Screen
// -----------------------------------------------------------------------------

@Composable
private fun AccountFieldCard(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    onSave: () -> Unit,
    placeholder: String? = null,
    footnote: String? = null
) {
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = AirShipColors.SecondaryCardBackground,
        tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            OutlinedTextField(
                value = value,
                onValueChange = onValueChange,
                label = { Text(label) },
                placeholder = placeholder?.let { hint -> { Text(hint) } },
                singleLine = true,
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier.fillMaxWidth()
            )
            if (!footnote.isNullOrBlank()) {
                Text(
                    text = footnote,
                    color = AirShipColors.TextSecondary,
                    fontSize = 12.sp
                )
            }
            Button(
                onClick = onSave,
                shape = CircleShape,
                colors = ButtonDefaults.buttonColors(
                    containerColor = AirShipColors.AccentCyan,
                    contentColor = AirShipColors.OnAccentForeground
                ),
                modifier = Modifier.align(Alignment.End)
            ) {
                Text(text = stringResource(R.string.airship_save), fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun ChangePasswordDialog(
    onConfirm: (currentPassword: String, newPassword: String, confirmPassword: String) -> Unit,
    onSendResetEmail: (() -> Unit)? = null,
    onDismiss: () -> Unit
) {
    var currentPassword by remember { mutableStateOf("") }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    val requirements = AuthValidation.evaluatePasswordRequirements(newPassword)
    val autofillManager = LocalAutofillManager.current

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(28.dp),
        containerColor = AirShipColors.SecondaryCardBackground,
        title = { Text(stringResource(R.string.airship_reset_password), color = AirShipColors.TextPrimary, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SecurePasswordTextField(
                    value = currentPassword,
                    onValueChange = { currentPassword = it },
                    label = stringResource(R.string.airship_current_password),
                    autofillContentType = ContentType.Password,
                    imeAction = ImeAction.Next
                )
                SecurePasswordTextField(
                    value = newPassword,
                    onValueChange = { newPassword = it },
                    label = stringResource(R.string.airship_new_password),
                    autofillContentType = ContentType.NewPassword,
                    imeAction = ImeAction.Next
                )
                SecurePasswordTextField(
                    value = confirmPassword,
                    onValueChange = { confirmPassword = it },
                    label = stringResource(R.string.airship_confirm_new_password),
                    autofillContentType = ContentType.NewPassword,
                    imeAction = ImeAction.Done
                )
                PasswordRequirementsChecklist(status = requirements)
                if (onSendResetEmail != null) {
                    TextButton(
                        onClick = {
                            onDismiss()
                            onSendResetEmail()
                        },
                        modifier = Modifier.align(Alignment.CenterHorizontally)
                    ) {
                        Text(
                            text = stringResource(R.string.airship_forgot_current_password_send_reset_email),
                            color = AirShipColors.AccentCyan,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium
                        )
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    autofillManager?.commit()
                    onConfirm(currentPassword, newPassword, confirmPassword)
                    onDismiss()
                },
                enabled = currentPassword.isNotEmpty() && requirements.satisfiesAll && newPassword == confirmPassword
            ) {
                Text(stringResource(R.string.airship_update), color = AirShipColors.AccentCyan, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.airship_cancel), color = AirShipColors.TextSecondary)
            }
        }
    )
}

@Composable
private fun DeleteCloudAccountDialog(
    onConfirm: (currentPassword: String) -> Unit,
    onDismiss: () -> Unit
) {
    var password by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(28.dp),
        containerColor = AirShipColors.SecondaryCardBackground,
        title = { Text(stringResource(R.string.airship_delete_account_2), color = AirShipColors.TextPrimary, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    stringResource(R.string.airship_enter_your_password_to_permanently_delete_your_a),
                    color = AirShipColors.TextSecondary
                )
                SecurePasswordTextField(
                    value = password,
                    onValueChange = { password = it },
                    label = stringResource(R.string.airship_current_password),
                    autofillContentType = ContentType.Password,
                    imeAction = ImeAction.Done
                )
            }
        },
        confirmButton = {
            TextButton(
                onClick = {
                    onConfirm(password)
                    onDismiss()
                },
                enabled = password.isNotEmpty()
            ) {
                Text(stringResource(R.string.airship_delete), color = AirShipColors.DestructiveRed, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.airship_cancel), color = AirShipColors.TextSecondary)
            }
        }
    )
}

@Composable
private fun CloudAccountSection(
    authSession: AuthSessionState,
    onRequestSignIn: () -> Unit,
    onSignOut: () -> Unit,
    onOpenResetPassword: () -> Unit
) {
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = AirShipColors.SecondaryCardBackground,
        tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                text = stringResource(R.string.airship_airship_account),
                color = AirShipColors.AccentCyan,
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold
            )
            when (authSession) {
                is AuthSessionState.SignedIn -> {
                    FilledTonalButton(
                        onClick = onOpenResetPassword,
                        shape = CircleShape,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(stringResource(R.string.airship_reset_password), fontWeight = FontWeight.SemiBold)
                    }
                    OutlinedButton(
                        onClick = onSignOut,
                        shape = CircleShape,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(stringResource(R.string.airship_sign_out), color = AirShipColors.TextPrimary, fontWeight = FontWeight.SemiBold)
                    }
                }
                AuthSessionState.SignedOut -> {
                    Text(
                        text = stringResource(R.string.airship_sign_in_to_sync_your_trust_list_and_authorize_au),
                        color = AirShipColors.TextSecondary,
                        fontSize = 13.sp
                    )
                    Button(
                        onClick = onRequestSignIn,
                        shape = CircleShape,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = AirShipColors.AccentCyan,
                            contentColor = AirShipColors.OnAccentForeground
                        ),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Text(stringResource(R.string.airship_sign_in_create_account), fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

@Composable
internal fun UserSettingsSubScreen(
    uiState: SettingsUiState,
    onBack: () -> Unit,
    onOpenEmojiPicker: () -> Unit,
    onSaveUsername: (String) -> Unit,
    onSaveDeviceName: (String) -> Unit,
    onDeleteAccount: () -> Unit,
    onRequestSignIn: () -> Unit = {},
    onSignOut: () -> Unit = {},
    onChangePassword: (String, String, String) -> Unit = { _, _, _ -> },
    onSendPasswordResetEmail: () -> Unit = {},
    onDeleteCloudAccount: (String) -> Unit = {},
    modifier: Modifier = Modifier
) {
    var usernameDraft by remember(uiState.profile.username) { mutableStateOf(uiState.profile.username) }
    var deviceNameDraft by remember(uiState.deviceName) { mutableStateOf(uiState.deviceName) }
    var isDeleteDialogVisible by remember { mutableStateOf(false) }
    var isChangePasswordVisible by remember { mutableStateOf(false) }
    var isDeleteCloudAccountVisible by remember { mutableStateOf(false) }

    if (isChangePasswordVisible) {
        ChangePasswordDialog(
            onConfirm = onChangePassword,
            onSendResetEmail = onSendPasswordResetEmail,
            onDismiss = { isChangePasswordVisible = false }
        )
    }

    if (isDeleteCloudAccountVisible) {
        DeleteCloudAccountDialog(
            onConfirm = onDeleteCloudAccount,
            onDismiss = { isDeleteCloudAccountVisible = false }
        )
    }

    if (isDeleteDialogVisible) {
        AlertDialog(
            onDismissRequest = { isDeleteDialogVisible = false },
            shape = RoundedCornerShape(28.dp),
            containerColor = AirShipColors.SecondaryCardBackground,
            title = { Text(stringResource(R.string.airship_delete_local_account_2), color = AirShipColors.TextPrimary, fontWeight = FontWeight.Bold) },
            text = {
                Text(
                    stringResource(R.string.airship_this_clears_your_local_username_and_emoji_and_re),
                    color = AirShipColors.TextSecondary
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    isDeleteDialogVisible = false
                    onDeleteAccount()
                }) {
                    Text(stringResource(R.string.airship_delete), color = AirShipColors.DestructiveRed, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { isDeleteDialogVisible = false }) {
                    Text(stringResource(R.string.airship_cancel), color = AirShipColors.TextSecondary)
                }
            }
        )
    }

    Column(
        modifier = modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 12.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        SubScreenTopBar(title = stringResource(R.string.airship_user_settings), onBack = onBack)
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = AirShipColors.SecondaryCardBackground,
            tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(vertical = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                ProfileEmojiAvatar(emoji = uiState.profile.avatarEmoji, onTapAvatar = onOpenEmojiPicker)
                Text(text = uiState.profile.username, color = AirShipColors.TextPrimary, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
                Text(text = stringResource(R.string.airship_tap_avatar_to_customize), color = AirShipColors.TextSecondary, fontSize = 12.sp)
            }
        }
        AccountFieldCard(
            label = stringResource(R.string.airship_username),
            value = usernameDraft,
            onValueChange = { usernameDraft = it },
            onSave = { onSaveUsername(usernameDraft) }
        )
        AccountFieldCard(
            label = stringResource(R.string.airship_device_name),
            value = deviceNameDraft,
            onValueChange = { deviceNameDraft = it },
            onSave = { onSaveDeviceName(deviceNameDraft) },
            placeholder = stringResource(R.string.airship_e_g_pixel_9),
            footnote = stringResource(R.string.airship_shown_alongside_your_name_to_nearby_airship_devi)
        )
        if (uiState.hasCloudAuthEnabled) {
            CloudAccountSection(
                authSession = uiState.authSession,
                onRequestSignIn = onRequestSignIn,
                onSignOut = onSignOut,
                onOpenResetPassword = { isChangePasswordVisible = true }
            )
        }
        val syncFootnote = if (uiState.authSession.isAuthenticated) {
            stringResource(R.string.airship_synced_with_your_airship_account_device_identity)
        } else {
            stringResource(R.string.airship_device_identity_keys_stay_stored_locally_on_this)
        }
        Text(
            text = syncFootnote,
            color = AirShipColors.TextSecondary,
            fontSize = 12.sp,
            modifier = Modifier.padding(horizontal = 4.dp)
        )
        if (uiState.hasCloudAuthEnabled && uiState.authSession.isAuthenticated) {
            OutlinedButton(
                onClick = { isDeleteCloudAccountVisible = true },
                modifier = Modifier.fillMaxWidth(),
                shape = CircleShape,
                border = BorderStroke(1.dp, AirShipColors.DestructiveRed.copy(alpha = 0.6f)),
                colors = ButtonDefaults.outlinedButtonColors(contentColor = AirShipColors.DestructiveRed)
            ) {
                Text(text = stringResource(R.string.airship_delete_account), fontWeight = FontWeight.SemiBold)
            }
        } else if (!uiState.hasCloudAuthEnabled) {
            OutlinedButton(
                onClick = { isDeleteDialogVisible = true },
                modifier = Modifier.fillMaxWidth(),
                shape = CircleShape,
                border = BorderStroke(1.dp, AirShipColors.DestructiveRed.copy(alpha = 0.6f)),
                colors = ButtonDefaults.outlinedButtonColors(contentColor = AirShipColors.DestructiveRed)
            ) {
                Text(text = stringResource(R.string.airship_delete_local_account), fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

// -----------------------------------------------------------------------------
// 3. Permissions & Local Network Discovery Sub-Screens
// -----------------------------------------------------------------------------

private fun permissionIcon(kind: AppPermissionKind): ImageVector = when (kind) {
    AppPermissionKind.Camera -> Icons.Rounded.CameraAlt
    AppPermissionKind.Files -> Icons.Rounded.Folder
    AppPermissionKind.LocalNetworkDiscovery -> Icons.Rounded.Wifi
    AppPermissionKind.Language -> Icons.Rounded.Language
}

@Composable
private fun permissionBadgeColor(status: AppPermissionStatus): Color = when (status) {
    AppPermissionStatus.Authorized -> AirShipColors.StatusGreen
    AppPermissionStatus.NotDetermined -> Color(0xFFFF9500)
    AppPermissionStatus.Denied -> AirShipColors.DestructiveRed
    AppPermissionStatus.Unavailable -> AirShipColors.TextSecondary
}

private fun openAndroidAppSettings(context: Context) {
    val intent = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
        Uri.fromParts("package", context.packageName, null)
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { context.startActivity(intent) }
}

private fun openAndroidAppLanguageSettings(context: Context) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        val localeIntent = Intent(
            Settings.ACTION_APP_LOCALE_SETTINGS,
            Uri.fromParts("package", context.packageName, null)
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (runCatching { context.startActivity(localeIntent) }.isSuccess) return
    }
    openAndroidAppSettings(context)
}

private fun ensureReceivedFilesDirectoryExists(context: Context): Boolean {
    val downloadsDir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
    val airShipDir = File(downloadsDir, TransferProtocolConstants.ReceivedFolderName)
    if (airShipDir.isDirectory || runCatching { airShipDir.mkdirs() }.getOrDefault(false)) {
        return true
    }
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
    val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/${TransferProtocolConstants.ReceivedFolderName}"
    val values = ContentValues().apply {
        put(MediaStore.Downloads.DISPLAY_NAME, ".airship_init")
        put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
        put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
    }
    return runCatching {
        val insertedUri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: return@runCatching false
        context.contentResolver.delete(insertedUri, null, null)
        true
    }.getOrDefault(false)
}

private fun openReceivedFilesFolder(context: Context) {
    val hasAirShipFolder = ensureReceivedFilesDirectoryExists(context)
    val documentId = if (hasAirShipFolder) {
        "primary:${Environment.DIRECTORY_DOWNLOADS}/${TransferProtocolConstants.ReceivedFolderName}"
    } else {
        "primary:${Environment.DIRECTORY_DOWNLOADS}"
    }
    val documentUri = DocumentsContract.buildDocumentUri(
        "com.android.externalstorage.documents",
        documentId
    )
    val folderIntent = Intent(Intent.ACTION_VIEW)
        .setDataAndType(documentUri, DocumentsContract.Document.MIME_TYPE_DIR)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    if (runCatching { context.startActivity(folderIntent) }.isSuccess) return

    val downloadsIntent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    runCatching { context.startActivity(downloadsIntent) }
}

@Composable
private fun OpenStorageFolderButton(
    folderPath: String,
    enabled: Boolean,
    onClick: () -> Unit
) {
    FilledTonalButton(
        onClick = onClick,
        enabled = enabled,
        shape = CircleShape,
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp),
        colors = ButtonDefaults.filledTonalButtonColors(
            containerColor = AirShipColors.SelectionHighlight,
            contentColor = AirShipColors.AccentCyan
        ),
        modifier = Modifier.fillMaxWidth()
    ) {
        Icon(
            imageVector = Icons.Rounded.FolderOpen,
            contentDescription = null,
            modifier = Modifier.size(16.dp)
        )
        Spacer(modifier = Modifier.size(8.dp))
        Text(text = stringResource(R.string.airship_open_str, folderPath), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun PermissionRowCard(
    item: AppPermissionItem,
    onAction: () -> Unit,
    storageFolderPath: String? = null,
    onOpenStorageFolder: (() -> Unit)? = null
) {
    val badgeColor = permissionBadgeColor(item.status)
    val rowModifier = if (item.kind.opensDedicatedDetailView) Modifier.clickable(onClick = onAction) else Modifier

    Surface(
        shape = RoundedCornerShape(20.dp),
        color = AirShipColors.SecondaryCardBackground,
        tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().then(rowModifier).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                val permissionTitle = stringResource(item.kind.titleRes)
                Box(
                    modifier = Modifier
                        .size(40.dp)
                        .clip(CircleShape)
                        .background(AirShipColors.AccentCyan.copy(alpha = 0.14f)),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        imageVector = permissionIcon(item.kind),
                        contentDescription = permissionTitle,
                        tint = AirShipColors.AccentCyan,
                        modifier = Modifier.size(20.dp)
                    )
                }
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(text = permissionTitle, color = AirShipColors.TextPrimary, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    Text(text = item.detailSummary.asString(), color = AirShipColors.TextSecondary, fontSize = 12.sp)
                    if (item.kind.showsStatusBadge) {
                        Surface(
                            shape = CircleShape,
                            color = badgeColor.copy(alpha = 0.14f)
                        ) {
                            Text(
                                text = stringResource(item.status.badgeLabelRes),
                                color = badgeColor,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp)
                            )
                        }
                    }
                }
                val actionLabelRes = item.action.buttonLabelRes
                if (item.action == AppPermissionAction.OpenDetailView) {
                    Icon(
                        imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                        contentDescription = stringResource(R.string.airship_open_details),
                        tint = AirShipColors.TextSecondary
                    )
                } else if (item.action == AppPermissionAction.RequestAccess && actionLabelRes != null) {
                    Button(
                        onClick = onAction,
                        shape = CircleShape,
                        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = AirShipColors.AccentCyan,
                            contentColor = AirShipColors.OnAccentForeground
                        )
                    ) {
                        Text(text = stringResource(actionLabelRes), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    }
                } else if (actionLabelRes != null) {
                    FilledTonalButton(
                        onClick = onAction,
                        shape = CircleShape,
                        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
                        colors = ButtonDefaults.filledTonalButtonColors(
                            containerColor = AirShipColors.SelectionHighlight,
                            contentColor = AirShipColors.AccentCyan
                        )
                    ) {
                        Text(text = stringResource(actionLabelRes), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
            if (storageFolderPath != null && onOpenStorageFolder != null) {
                OpenStorageFolderButton(
                    folderPath = storageFolderPath,
                    enabled = item.status == AppPermissionStatus.Authorized,
                    onClick = onOpenStorageFolder
                )
            }
        }
    }
}

@Composable
internal fun PermissionsSubScreen(
    uiState: SettingsUiState,
    onBack: () -> Unit,
    onRefreshPermissions: () -> Unit,
    onOpenLocalNetworkDetail: () -> Unit,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val permissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) {
        onRefreshPermissions()
    }

    Column(
        modifier = modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        SubScreenTopBar(title = stringResource(R.string.airship_permissions), onBack = onBack)
        uiState.permissionItems.forEach { item ->
            val isFilesPermission = item.kind == AppPermissionKind.Files
            PermissionRowCard(
                item = item,
                onAction = {
                    when (item.action) {
                        AppPermissionAction.RequestAccess -> {
                            if (item.runtimePermissions.isNotEmpty()) {
                                permissionLauncher.launch(item.runtimePermissions.toTypedArray())
                            }
                        }
                        AppPermissionAction.OpenSystemSettings -> {
                            if (item.kind == AppPermissionKind.Language) {
                                openAndroidAppLanguageSettings(context)
                            } else {
                                openAndroidAppSettings(context)
                            }
                        }
                        AppPermissionAction.OpenDetailView -> onOpenLocalNetworkDetail()
                        AppPermissionAction.None -> Unit
                    }
                },
                storageFolderPath = if (isFilesPermission) uiState.destinationFolderPath else null,
                onOpenStorageFolder = if (isFilesPermission) {
                    {
                        if (item.status == AppPermissionStatus.Authorized) {
                            openReceivedFilesFolder(context)
                        }
                    }
                } else {
                    null
                }
            )
        }
    }
}

@Composable
internal fun LocalNetworkDiscoverySubScreen(
    uiState: SettingsUiState,
    onBack: () -> Unit,
    onRestartNetwork: () -> Unit,
    onResetCertificate: () -> Unit,
    modifier: Modifier = Modifier
) {
    var isResetConfirmVisible by remember { mutableStateOf(false) }

    if (isResetConfirmVisible) {
        AlertDialog(
            onDismissRequest = { isResetConfirmVisible = false },
            shape = RoundedCornerShape(28.dp),
            containerColor = AirShipColors.SecondaryCardBackground,
            title = { Text(stringResource(R.string.airship_reset_identity_certificate_2), color = AirShipColors.TextPrimary, fontWeight = FontWeight.Bold) },
            text = {
                Text(
                    stringResource(R.string.airship_peers_that_previously_trusted_this_device_will_n),
                    color = AirShipColors.TextSecondary
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    isResetConfirmVisible = false
                    onResetCertificate()
                }) {
                    Text(stringResource(R.string.airship_reset), color = AirShipColors.DestructiveRed, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { isResetConfirmVisible = false }) {
                    Text(stringResource(R.string.airship_cancel), color = AirShipColors.TextSecondary)
                }
            }
        )
    }

    Column(
        modifier = modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 12.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        SubScreenTopBar(title = stringResource(R.string.airship_local_network_discovery), onBack = onBack)
        Surface(
            shape = RoundedCornerShape(20.dp),
            color = AirShipColors.SecondaryCardBackground,
            tonalElevation = 0.dp,
        shadowElevation = 2.dp,
        border = BorderStroke(1.dp, AirShipColors.CardBorder),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                modifier = Modifier.fillMaxWidth().padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(text = stringResource(R.string.airship_interface_status), color = AirShipColors.TextPrimary, fontWeight = FontWeight.Medium)
                    val statusColor = when (uiState.networkState) {
                        is NetworkInterfaceState.Active -> AirShipColors.StatusGreen
                        is NetworkInterfaceState.Failed, is NetworkInterfaceState.Stopped -> AirShipColors.DestructiveRed
                        else -> Color(0xFFFF9500)
                    }
                    Text(text = uiState.networkStatus.asString(), color = statusColor, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(text = stringResource(R.string.airship_save_location), color = AirShipColors.TextPrimary, fontWeight = FontWeight.Medium)
                    Text(text = uiState.destinationFolderPath, color = AirShipColors.TextSecondary, fontSize = 13.sp)
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(text = stringResource(R.string.airship_certificate_fingerprint), color = AirShipColors.TextSecondary, fontSize = 12.sp)
                    Text(
                        text = uiState.certificateFingerprint,
                        color = AirShipColors.TextPrimary,
                        fontSize = 11.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }
        FilledTonalButton(
            onClick = onRestartNetwork,
            enabled = !uiState.isRestartingNetwork,
            modifier = Modifier.fillMaxWidth(),
            shape = CircleShape,
            colors = ButtonDefaults.filledTonalButtonColors(
                containerColor = AirShipColors.SecondaryCardBackground,
                contentColor = AirShipColors.AccentCyan
            )
        ) {
            if (uiState.isRestartingNetwork) {
                CircularProgressIndicator(color = AirShipColors.AccentCyan, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
            } else {
                Icon(imageVector = Icons.Rounded.Refresh, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(modifier = Modifier.size(8.dp))
                Text(text = stringResource(R.string.airship_restart_local_network), fontWeight = FontWeight.SemiBold)
            }
        }
        OutlinedButton(
            onClick = { isResetConfirmVisible = true },
            modifier = Modifier.fillMaxWidth(),
            shape = CircleShape,
            border = BorderStroke(1.dp, AirShipColors.DestructiveRed.copy(alpha = 0.6f)),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = AirShipColors.DestructiveRed)
        ) {
            Text(text = stringResource(R.string.airship_reset_identity_certificate), fontWeight = FontWeight.SemiBold)
        }
    }
}
