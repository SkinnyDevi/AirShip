package com.airship.features.auth

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.RadioButtonUnchecked
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalAutofillManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.password
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipFeedbackCard
import com.skdvcsm.airship.R

@Composable
private fun PasswordRequirementRow(
    label: String,
    isSatisfied: Boolean
) {
    val tint = if (isSatisfied) AirShipColors.StatusGreen else AirShipColors.TextSecondary
    Row(
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = if (isSatisfied) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(15.dp)
        )
        Text(
            text = label,
            color = tint,
            fontSize = 12.sp,
            fontWeight = if (isSatisfied) FontWeight.Medium else FontWeight.Normal
        )
    }
}

@Composable
fun PasswordRequirementsChecklist(
    status: PasswordRequirementStatus,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        PasswordRequirementRow(stringResource(R.string.airship_at_least_8_characters), status.hasMinimumLength)
        PasswordRequirementRow(stringResource(R.string.airship_one_uppercase_letter_a_z), status.hasUppercase)
        PasswordRequirementRow(stringResource(R.string.airship_one_lowercase_letter_a_z), status.hasLowercase)
        PasswordRequirementRow(stringResource(R.string.airship_one_number_0_9), status.hasNumeric)
        PasswordRequirementRow(stringResource(R.string.airship_one_special_character), status.hasSpecialCharacter)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AuthModeSelector(
    selectedMode: AuthMode,
    onSelectMode: (AuthMode) -> Unit
) {
    val modes = AuthMode.entries
    SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
        modes.forEachIndexed { index, mode ->
            SegmentedButton(
                selected = mode == selectedMode,
                onClick = { onSelectMode(mode) },
                shape = SegmentedButtonDefaults.itemShape(index = index, count = modes.size),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = AirShipColors.AccentCyan,
                    activeContentColor = AirShipColors.OnAccentForeground,
                    inactiveContainerColor = Color.Transparent,
                    inactiveContentColor = AirShipColors.TextPrimary,
                    activeBorderColor = AirShipColors.AccentCyan,
                    inactiveBorderColor = AirShipColors.TextSecondary.copy(alpha = 0.30f)
                )
            ) {
                Text(text = stringResource(mode.titleRes), fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
fun SecurePasswordTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    autofillContentType: ContentType,
    modifier: Modifier = Modifier,
    imeAction: ImeAction = ImeAction.Done,
    onImeDone: () -> Unit = {}
) {
    var isPasswordVisible by remember { mutableStateOf(false) }

    OutlinedTextField(
        value = value,
        onValueChange = onValueChange,
        label = { Text(label) },
        singleLine = true,
        visualTransformation = if (isPasswordVisible) {
            VisualTransformation.None
        } else {
            PasswordVisualTransformation()
        },
        keyboardOptions = KeyboardOptions(
            keyboardType = KeyboardType.Password,
            autoCorrectEnabled = false,
            imeAction = imeAction
        ),
        keyboardActions = KeyboardActions(onDone = { onImeDone() }),
        trailingIcon = {
            IconButton(onClick = { isPasswordVisible = !isPasswordVisible }) {
                Icon(
                    imageVector = if (isPasswordVisible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                    contentDescription = if (isPasswordVisible) {
                        stringResource(R.string.airship_hide_password)
                    } else {
                        stringResource(R.string.airship_show_password)
                    },
                    tint = AirShipColors.TextSecondary
                )
            }
        },
        shape = RoundedCornerShape(14.dp),
        modifier = modifier
            .fillMaxWidth()
            .semantics {
                password()
                contentType = autofillContentType
            }
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AuthFlowSheet(
    viewModel: AuthViewModel,
    onDismiss: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val autofillManager = LocalAutofillManager.current
    var isForgotPasswordPresented by remember { mutableStateOf(false) }
    var forgotPasswordViewModel by remember { mutableStateOf<ForgotPasswordViewModel?>(null) }
    val submitWithAutofillCommit: () -> Unit = {
        autofillManager?.commit()
        viewModel.submit()
    }

    if (isForgotPasswordPresented) {
        forgotPasswordViewModel?.let { forgotViewModel ->
            ForgotPasswordSheet(
                viewModel = forgotViewModel,
                onDismiss = { isForgotPasswordPresented = false }
            )
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = AirShipColors.PrimaryBackground,
        dragHandle = {
            BottomSheetDefaults.DragHandle(color = AirShipColors.TextSecondary.copy(alpha = 0.4f))
        }
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                text = stringResource(uiState.mode.titleRes),
                color = AirShipColors.TextPrimary,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold
            )
            AuthModeSelector(
                selectedMode = uiState.mode,
                onSelectMode = viewModel::selectMode
            )
            if (uiState.mode == AuthMode.CreateAccount) {
                OutlinedTextField(
                    value = uiState.username,
                    onValueChange = viewModel::updateUsername,
                    label = { Text(stringResource(R.string.airship_username)) },
                    singleLine = true,
                    shape = RoundedCornerShape(14.dp),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            OutlinedTextField(
                value = uiState.email,
                onValueChange = viewModel::updateEmail,
                label = { Text(stringResource(R.string.airship_email)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(
                    keyboardType = KeyboardType.Email,
                    autoCorrectEnabled = false,
                    imeAction = ImeAction.Next
                ),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics {
                        contentType = ContentType.EmailAddress + ContentType.Username
                    }
            )
            SecurePasswordTextField(
                value = uiState.password,
                onValueChange = viewModel::updatePassword,
                label = stringResource(R.string.airship_password),
                autofillContentType = if (uiState.mode == AuthMode.CreateAccount) {
                    ContentType.NewPassword
                } else {
                    ContentType.Password
                },
                imeAction = if (uiState.mode == AuthMode.CreateAccount) ImeAction.Next else ImeAction.Done,
                onImeDone = {
                    if (uiState.mode == AuthMode.SignIn) submitWithAutofillCommit()
                }
            )
            if (uiState.mode == AuthMode.CreateAccount) {
                SecurePasswordTextField(
                    value = uiState.confirmPassword,
                    onValueChange = viewModel::updateConfirmPassword,
                    label = stringResource(R.string.airship_confirm_password),
                    autofillContentType = ContentType.NewPassword,
                    imeAction = ImeAction.Done,
                    onImeDone = submitWithAutofillCommit
                )
                PasswordRequirementsChecklist(status = uiState.passwordRequirements)
            }
            uiState.errorMessage?.let { error ->
                AirShipFeedbackCard(
                    message = error.asString(),
                    accentColor = AirShipColors.DestructiveRed,
                    icon = Icons.Rounded.ErrorOutline,
                    onDismiss = viewModel::dismissFeedback
                )
            } ?: uiState.infoMessage?.let { info ->
                AirShipFeedbackCard(
                    message = info.asString(),
                    accentColor = AirShipColors.StatusGreen,
                    icon = Icons.Rounded.CheckCircle,
                    onDismiss = viewModel::dismissFeedback
                )
            }
            val submitButtonContainerColor by animateColorAsState(
                targetValue = if (uiState.canSubmit) {
                    AirShipColors.AccentCyan
                } else {
                    AirShipColors.SecondaryCardBackground
                },
                animationSpec = tween(durationMillis = 200),
                label = "authSubmitContainerColor"
            )
            val submitButtonContentColor by animateColorAsState(
                targetValue = if (uiState.canSubmit) {
                    AirShipColors.OnAccentForeground
                } else {
                    AirShipColors.TextSecondary
                },
                animationSpec = tween(durationMillis = 200),
                label = "authSubmitContentColor"
            )
            val submitButtonAlpha by animateFloatAsState(
                targetValue = if (uiState.canSubmit) 1f else 0.6f,
                animationSpec = tween(durationMillis = 200),
                label = "authSubmitAlpha"
            )
            Button(
                onClick = submitWithAutofillCommit,
                enabled = uiState.canSubmit,
                shape = CircleShape,
                colors = ButtonDefaults.buttonColors(
                    containerColor = submitButtonContainerColor,
                    contentColor = submitButtonContentColor,
                    disabledContainerColor = submitButtonContainerColor,
                    disabledContentColor = submitButtonContentColor
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .alpha(submitButtonAlpha)
            ) {
                if (uiState.isSubmitting) {
                    CircularProgressIndicator(
                        color = submitButtonContentColor,
                        strokeWidth = 2.dp,
                        modifier = Modifier.size(18.dp)
                    )
                } else {
                    Text(
                        text = stringResource(uiState.mode.submitButtonTitleRes),
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(vertical = 4.dp)
                    )
                }
            }
            if (uiState.mode == AuthMode.SignIn) {
                TextButton(
                    onClick = {
                        forgotPasswordViewModel = viewModel.makeForgotPasswordViewModel()
                        isForgotPasswordPresented = true
                    },
                    enabled = !uiState.isSubmitting,
                    modifier = Modifier.align(Alignment.CenterHorizontally)
                ) {
                    Text(text = stringResource(R.string.airship_forgot_password), color = AirShipColors.AccentCyan)
                }
            }
        }
    }
}
