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
import androidx.compose.material.icons.rounded.MarkEmailRead
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.skdvcsm.airship.R

@Composable
private fun ForgotPasswordFeedbackBanner(
    text: String,
    accentColor: Color,
    icon: ImageVector
) {
    Surface(
        shape = RoundedCornerShape(12.dp),
        color = accentColor.copy(alpha = 0.14f),
        modifier = Modifier.fillMaxWidth()
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = accentColor,
                modifier = Modifier.size(18.dp)
            )
            Text(
                text = text,
                color = accentColor,
                fontSize = 13.sp,
                modifier = Modifier.weight(1f)
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ForgotPasswordSheet(
    viewModel: ForgotPasswordViewModel,
    onDismiss: () -> Unit
) {
    val uiState by viewModel.uiState.collectAsState()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val isPrimaryActionEnabled = uiState.didSendResetEmail || uiState.canSubmit

    val buttonContainerColor by animateColorAsState(
        targetValue = when {
            uiState.didSendResetEmail -> AirShipColors.StatusGreen
            isPrimaryActionEnabled -> AirShipColors.AccentCyan
            else -> AirShipColors.SecondaryCardBackground
        },
        animationSpec = tween(durationMillis = 200),
        label = "forgotPasswordButtonColor"
    )
    val buttonContentColor by animateColorAsState(
        targetValue = if (isPrimaryActionEnabled) {
            AirShipColors.OnAccentForeground
        } else {
            AirShipColors.TextSecondary
        },
        animationSpec = tween(durationMillis = 200),
        label = "forgotPasswordButtonContentColor"
    )
    val buttonAlpha by animateFloatAsState(
        targetValue = if (isPrimaryActionEnabled) 1f else 0.6f,
        animationSpec = tween(durationMillis = 200),
        label = "forgotPasswordButtonAlpha"
    )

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
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Icon(
                imageVector = Icons.Rounded.MarkEmailRead,
                contentDescription = null,
                tint = AirShipColors.AccentCyan,
                modifier = Modifier.size(40.dp)
            )
            Text(
                text = stringResource(R.string.airship_forgot_password),
                color = AirShipColors.TextPrimary,
                fontSize = 20.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = stringResource(R.string.airship_enter_your_account_email_address_and_we_ll_send),
                color = AirShipColors.TextSecondary,
                fontSize = 13.sp,
                textAlign = TextAlign.Center
            )

            uiState.errorMessage?.let { error ->
                ForgotPasswordFeedbackBanner(
                    text = error.asString(),
                    accentColor = AirShipColors.DestructiveRed,
                    icon = Icons.Rounded.ErrorOutline
                )
            } ?: uiState.statusMessage?.let { status ->
                ForgotPasswordFeedbackBanner(
                    text = status.asString(),
                    accentColor = AirShipColors.StatusGreen,
                    icon = Icons.Rounded.CheckCircle
                )
            }

            OutlinedTextField(
                value = uiState.email,
                onValueChange = viewModel::updateEmail,
                label = { Text(stringResource(R.string.airship_email)) },
                singleLine = true,
                enabled = !uiState.isSubmitting,
                keyboardOptions = KeyboardOptions(
                    keyboardType = KeyboardType.Email,
                    autoCorrectEnabled = false,
                    imeAction = ImeAction.Done
                ),
                keyboardActions = KeyboardActions(
                    onDone = {
                        if (uiState.canSubmit) viewModel.sendResetEmail()
                    }
                ),
                shape = RoundedCornerShape(14.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics { contentType = ContentType.EmailAddress }
            )

            Button(
                onClick = {
                    if (uiState.didSendResetEmail) {
                        onDismiss()
                    } else {
                        viewModel.sendResetEmail()
                    }
                },
                enabled = isPrimaryActionEnabled,
                shape = CircleShape,
                colors = ButtonDefaults.buttonColors(
                    containerColor = buttonContainerColor,
                    contentColor = buttonContentColor,
                    disabledContainerColor = buttonContainerColor,
                    disabledContentColor = buttonContentColor
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .alpha(buttonAlpha)
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.padding(vertical = 4.dp)
                ) {
                    if (uiState.isSubmitting) {
                        CircularProgressIndicator(
                            color = buttonContentColor,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(18.dp)
                        )
                    } else if (uiState.didSendResetEmail) {
                        Icon(
                            imageVector = Icons.Rounded.CheckCircle,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                    Text(
                        text = if (uiState.didSendResetEmail) {
                            stringResource(R.string.airship_done)
                        } else {
                            stringResource(R.string.airship_send_reset_link)
                        },
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            TextButton(onClick = onDismiss) {
                Text(text = stringResource(R.string.airship_close), color = AirShipColors.TextSecondary)
            }
        }
    }
}
