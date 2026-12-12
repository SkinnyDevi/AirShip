package com.airship

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.ViewModelProvider
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipTheme
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.ResolvedAppearanceScheme
import com.airship.designsystem.TransferModeOption
import com.airship.designsystem.resolveAppearanceScheme
import com.airship.features.auth.AuthFlowSheet
import com.airship.features.auth.AuthViewModel
import com.airship.features.receive.ReceiveScreen
import com.airship.features.receive.ReceiveScreenStatus
import com.airship.features.receive.ReceiveViewModel
import com.airship.features.send.SendScreen
import com.airship.features.send.SendViewModel
import com.airship.features.settings.SettingsScreen
import com.airship.features.settings.SettingsViewModel
import com.airship.features.trustlist.TrustListScreen
import com.airship.features.trustlist.TrustListViewModel

@Composable
private fun TransferTabContent(
    selectedMode: TransferModeOption,
    onSelectMode: (TransferModeOption) -> Unit,
    sendViewModel: SendViewModel,
    receiveViewModel: ReceiveViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit
) {
    if (selectedMode == TransferModeOption.Send) {
        SendScreen(
            viewModel = sendViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected,
            selectedMode = selectedMode,
            onSelectMode = onSelectMode
        )
    } else {
        ReceiveScreen(
            viewModel = receiveViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected,
            selectedMode = selectedMode,
            onSelectMode = onSelectMode
        )
    }
}

@Composable
private fun ActiveTabContent(
    activeTab: AppNavigationTab,
    selectedMode: TransferModeOption,
    onSelectMode: (TransferModeOption) -> Unit,
    sendViewModel: SendViewModel,
    receiveViewModel: ReceiveViewModel,
    trustListViewModel: TrustListViewModel,
    settingsViewModel: SettingsViewModel,
    onRequestSignIn: () -> Unit,
    onTabSelected: (AppNavigationTab) -> Unit
) {
    when (activeTab) {
        AppNavigationTab.Transfer -> TransferTabContent(
            selectedMode = selectedMode,
            onSelectMode = onSelectMode,
            sendViewModel = sendViewModel,
            receiveViewModel = receiveViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected
        )
        AppNavigationTab.TrustList -> TrustListScreen(
            viewModel = trustListViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected,
            onRequestSignIn = onRequestSignIn
        )
        AppNavigationTab.Settings -> SettingsScreen(
            viewModel = settingsViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected,
            onRequestSignIn = onRequestSignIn
        )
    }
}

@Composable
private fun AirShipRootContent(
    container: AppContainer
) {
    var activeTab by rememberSaveable { mutableStateOf(AppNavigationTab.Transfer) }
    var selectedMode by rememberSaveable { mutableStateOf(TransferModeOption.Receive) }
    var isAuthSheetVisible by rememberSaveable { mutableStateOf(false) }
    val authViewModel = remember(container) {
        container.createAuthViewModel(onAuthenticated = { isAuthSheetVisible = false })
    }
    val receiveUiState by container.receiveViewModel.uiState.collectAsState()

    LaunchedEffect(receiveUiState.screenStatus) {
        if (receiveUiState.screenStatus is ReceiveScreenStatus.PackageReceived) {
            activeTab = AppNavigationTab.Transfer
            selectedMode = TransferModeOption.Receive
        }
    }

    if (isAuthSheetVisible) {
        AuthFlowSheet(
            viewModel = authViewModel,
            onDismiss = { isAuthSheetVisible = false }
        )
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(AirShipColors.PrimaryDarkBackground)
            .systemBarsPadding()
    ) {
        ActiveTabContent(
            activeTab = activeTab,
            selectedMode = selectedMode,
            onSelectMode = { selectedMode = it },
            sendViewModel = container.sendViewModel,
            receiveViewModel = container.receiveViewModel,
            trustListViewModel = container.trustListViewModel,
            settingsViewModel = container.settingsViewModel,
            onRequestSignIn = {
                authViewModel.resetForm()
                isAuthSheetVisible = true
            },
            onTabSelected = { activeTab = it }
        )
    }
}

@Composable
private fun AirShipAppShell(
    container: AppContainer,
    onApplyBarStyle: (SystemBarStyle) -> Unit
) {
    val settingsUiState by container.settingsViewModel.uiState.collectAsState()
    val resolvedScheme = resolveAppearanceScheme(
        mode = settingsUiState.appearanceMode,
        isSystemInDarkTheme = isSystemInDarkTheme()
    )
    SideEffect {
        val barStyle = if (resolvedScheme == ResolvedAppearanceScheme.Light) {
            SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
        } else {
            SystemBarStyle.dark(Color.TRANSPARENT)
        }
        onApplyBarStyle(barStyle)
    }
    AirShipTheme(appearanceMode = settingsUiState.appearanceMode) {
        AirShipRootContent(container = container)
    }
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT)
        )
        val appContainer = (application as AirShipApplication).appContainer
        val sessionViewModel = ViewModelProvider(
            this,
            AirShipViewModelFactory(appContainer)
        )[AirShipSessionViewModel::class.java]
        val container = sessionViewModel.container

        setContent {
            AirShipAppShell(
                container = container,
                onApplyBarStyle = { barStyle ->
                    enableEdgeToEdge(statusBarStyle = barStyle, navigationBarStyle = barStyle)
                }
            )
        }
    }
}
