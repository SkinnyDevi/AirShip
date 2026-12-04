package com.airship.features.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipDimens
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.FloatingBottomBar

private object SettingsScreenMetrics {
    val ScreenPadding = 16.dp
    val SectionSpacing = 20.dp
    val HeaderBottomSpacing = 8.dp
    val SectionCardPadding = 16.dp
    val SectionContentSpacing = 12.dp
    val FingerprintSpacing = 4.dp
    val ResetButtonCornerRadius = 12.dp
    val TitleFontSize = 22.sp
    val SectionHeaderFontSize = 13.sp
}

@Composable
private fun SettingsSection(
    title: String,
    content: @Composable () -> Unit
) {
    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(SettingsScreenMetrics.HeaderBottomSpacing)
    ) {
        Text(
            text = title,
            color = AirShipColors.AccentCyan,
            fontSize = SettingsScreenMetrics.SectionHeaderFontSize,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(horizontal = 4.dp)
        )
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(AirShipDimens.CardCornerRadius))
                .background(AirShipColors.SecondaryCardBackground)
                .padding(SettingsScreenMetrics.SectionCardPadding),
            verticalArrangement = Arrangement.spacedBy(SettingsScreenMetrics.SectionContentSpacing)
        ) {
            content()
        }
    }
}

@Composable
private fun SettingsSectionsContent(
    uiState: SettingsUiState,
    onAliasChanged: (String) -> Unit,
    onResetCertificate: () -> Unit,
    modifier: Modifier = Modifier
) {
    Column(
        modifier = modifier.fillMaxWidth().verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(SettingsScreenMetrics.SectionSpacing)
    ) {
        SettingsSection(title = "Device Configuration") {
            OutlinedTextField(
                value = uiState.deviceAlias,
                onValueChange = onAliasChanged,
                label = { Text("Device Alias") },
                modifier = Modifier.fillMaxWidth()
            )
        }
        SettingsSection(title = "Storage & Permissions") {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(text = "Save Location", color = AirShipColors.TextPrimary)
                Text(text = uiState.destinationFolderPath, color = AirShipColors.TextSecondary)
            }
        }
        SettingsSection(title = "Network & Security") {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(text = "Interface Status", color = AirShipColors.TextPrimary)
                Text(text = uiState.networkStatus, color = AirShipColors.StatusGreen)
            }
            Column(verticalArrangement = Arrangement.spacedBy(SettingsScreenMetrics.FingerprintSpacing)) {
                Text(text = "Certificate Fingerprint", color = AirShipColors.TextSecondary, fontSize = 12.sp)
                Text(
                    text = uiState.certificateFingerprint,
                    color = AirShipColors.TextPrimary,
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace
                )
            }
            Button(
                onClick = onResetCertificate,
                colors = ButtonDefaults.buttonColors(
                    containerColor = AirShipColors.DestructiveRed,
                    contentColor = AirShipColors.TextPrimary
                ),
                shape = RoundedCornerShape(SettingsScreenMetrics.ResetButtonCornerRadius)
            ) {
                Text(text = "Reset Identity Certificate")
            }
        }
    }
}

@Composable
fun SettingsScreen(
    viewModel: SettingsViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit,
    modifier: Modifier = Modifier
) {
    val uiState by viewModel.uiState.collectAsState()

    Box(modifier = modifier.fillMaxSize().background(AirShipColors.PrimaryDarkBackground)) {
        Column(
            modifier = Modifier.fillMaxSize().padding(SettingsScreenMetrics.ScreenPadding),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(SettingsScreenMetrics.SectionSpacing)
        ) {
            Text(
                text = "Settings",
                color = AirShipColors.TextPrimary,
                fontSize = SettingsScreenMetrics.TitleFontSize,
                fontWeight = FontWeight.Bold
            )
            SettingsSectionsContent(
                uiState = uiState,
                onAliasChanged = viewModel::updateDeviceAlias,
                onResetCertificate = viewModel::resetCertificate,
                modifier = Modifier.weight(1f)
            )
            FloatingBottomBar(currentTab = activeTab, onTabSelected = onTabSelected)
        }
    }
}
