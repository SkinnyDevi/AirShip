package com.airship

import android.content.res.Configuration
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.lifecycleScope
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.platform.AndroidTransferVibrator
import com.airship.corebridge.rustcore.RustAirShipCoreBridge
import com.airship.designsystem.AirShipColors
import com.airship.designsystem.AirShipLocalization
import com.airship.designsystem.AirShipTheme
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.ResolvedAppearanceScheme
import com.airship.designsystem.TransferModeOption
import com.airship.designsystem.resolveAppearanceScheme
import com.airship.features.auth.AccountDeviceRegistryCoordinator
import com.airship.features.auth.AuthFlowSheet
import com.airship.features.auth.AuthViewModel
import com.airship.features.auth.DnsEmailDomainValidator
import com.airship.features.auth.TrustedContactsSyncCoordinator
import com.airship.features.home.HomeViewModel
import com.airship.features.receive.ReceiveScreen
import com.airship.features.receive.ReceiveScreenStatus
import com.airship.features.receive.ReceiveViewModel
import com.airship.features.send.SendScreen
import com.airship.features.send.SendViewModel
import com.airship.features.settings.AndroidPermissionInspector
import com.airship.features.settings.SettingsScreen
import com.airship.features.settings.SettingsViewModel
import com.airship.features.settings.SharedPreferencesAppearanceStore
import com.airship.features.settings.SharedPreferencesUserAccountStore
import com.airship.features.settings.formattedAppVersionDescription
import com.airship.features.trustlist.TrustListScreen
import com.airship.features.trustlist.TrustListViewModel
import com.airship.firebase.FirebaseAppBootstrap
import com.skdvcsm.airship.R
import kotlinx.coroutines.launch

@Composable
private fun TransferTabContent(
    selectedMode: TransferModeOption,
    sendViewModel: SendViewModel,
    receiveViewModel: ReceiveViewModel,
    activeTab: AppNavigationTab,
    onTabSelected: (AppNavigationTab) -> Unit
) {
    if (selectedMode == TransferModeOption.Send) {
        SendScreen(
            viewModel = sendViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected
        )
    } else {
        ReceiveScreen(
            viewModel = receiveViewModel,
            activeTab = activeTab,
            onTabSelected = onTabSelected
        )
    }
}

@Composable
private fun ActiveTabContent(
    activeTab: AppNavigationTab,
    selectedMode: TransferModeOption,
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
private fun TransferModeSyncEffects(
    homeViewModel: HomeViewModel,
    sendViewModel: SendViewModel,
    receiveViewModel: ReceiveViewModel
) {
    val sendUiState by sendViewModel.uiState.collectAsState()
    val receiveUiState by receiveViewModel.uiState.collectAsState()

    LaunchedEffect(sendUiState.selectedMode) {
        if (sendUiState.selectedMode != TransferModeOption.Receive) return@LaunchedEffect
        homeViewModel.updateSelectedMode(TransferModeOption.Receive)
        sendViewModel.updateSelectedMode(TransferModeOption.Send)
    }

    LaunchedEffect(receiveUiState.selectedMode) {
        if (receiveUiState.selectedMode != TransferModeOption.Send) return@LaunchedEffect
        homeViewModel.updateSelectedMode(TransferModeOption.Send)
        receiveViewModel.updateSelectedMode(TransferModeOption.Receive)
    }
}

@Composable
private fun AirShipRootContent(
    homeViewModel: HomeViewModel,
    sendViewModel: SendViewModel,
    receiveViewModel: ReceiveViewModel,
    trustListViewModel: TrustListViewModel,
    settingsViewModel: SettingsViewModel,
    authViewModel: AuthViewModel,
    isAuthSheetVisible: Boolean,
    onRequestSignIn: () -> Unit,
    onDismissAuthSheet: () -> Unit
) {
    var activeTab by rememberSaveable { mutableStateOf(AppNavigationTab.Transfer) }
    val homeUiState by homeViewModel.uiState.collectAsState()
    val receiveUiState by receiveViewModel.uiState.collectAsState()

    TransferModeSyncEffects(homeViewModel, sendViewModel, receiveViewModel)

    LaunchedEffect(Unit) {
        receiveViewModel.startObserving()
    }

    LaunchedEffect(receiveUiState.screenStatus) {
        if (receiveUiState.screenStatus is ReceiveScreenStatus.PackageReceived) {
            activeTab = AppNavigationTab.Transfer
            homeViewModel.updateSelectedMode(TransferModeOption.Receive)
        }
    }

    if (isAuthSheetVisible) {
        AuthFlowSheet(
            viewModel = authViewModel,
            onDismiss = onDismissAuthSheet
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
            selectedMode = homeUiState.selectedMode,
            sendViewModel = sendViewModel,
            receiveViewModel = receiveViewModel,
            trustListViewModel = trustListViewModel,
            settingsViewModel = settingsViewModel,
            onRequestSignIn = onRequestSignIn,
            onTabSelected = { activeTab = it }
        )
    }
}

class MainActivity : ComponentActivity() {
    private var activeBridge: AirShipCoreBridge? = null
    private var trustedContactsCoordinator: TrustedContactsSyncCoordinator? = null
    private var activeSettingsViewModel: SettingsViewModel? = null
    private var wasStoppedInBackground: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        syncConfiguredAppLocale(resources.configuration)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT)
        )

        val coreBridge = RustAirShipCoreBridge(applicationContext)
        val userAccountStore = SharedPreferencesUserAccountStore(applicationContext)
        val cloudServices = FirebaseAppBootstrap.createCloudServices(applicationContext)
        val deviceRegistryCoordinator = AccountDeviceRegistryCoordinator(
            coreBridge = coreBridge,
            registry = cloudServices.deviceRegistry
        )
        var onTrustContactsReconciled: () -> Unit = {}
        val contactsSyncCoordinator = TrustedContactsSyncCoordinator(
            coreBridge = coreBridge,
            authSessionProvider = cloudServices.authService,
            trustedContactsStore = cloudServices.trustedContactsStore,
            onContactsReconciled = { onTrustContactsReconciled() }
        )
        activeBridge = coreBridge
        trustedContactsCoordinator = contactsSyncCoordinator

        val transferVibrator = AndroidTransferVibrator(applicationContext)
        val homeViewModel = HomeViewModel(coreBridge)
        val sendViewModel = SendViewModel(
            coreBridge = coreBridge,
            transferConfirmationAlert = transferVibrator
        )
        val receiveViewModel = ReceiveViewModel(
            coreBridge = coreBridge,
            incomingPackageAlert = transferVibrator,
            transferConfirmationAlert = transferVibrator,
            authSessionProvider = cloudServices.authService
        )
        val trustListViewModel = TrustListViewModel(
            coreBridge = coreBridge,
            authSessionProvider = cloudServices.authService,
            peerDirectoryLookup = cloudServices.peerDirectoryLookup,
            ownAccountDeviceProvider = deviceRegistryCoordinator,
            trustedContactsCoordinator = contactsSyncCoordinator
        )
        onTrustContactsReconciled = { trustListViewModel.loadPeers() }
        contactsSyncCoordinator.startObserving(lifecycleScope)
        val emailDomainValidator = DnsEmailDomainValidator()
        val settingsViewModel = SettingsViewModel(
            coreBridge = coreBridge,
            appearanceStore = SharedPreferencesAppearanceStore(applicationContext),
            userAccountStore = userAccountStore,
            cloudUserAccountStore = cloudServices.cloudUserAccountStore,
            permissionInspector = AndroidPermissionInspector(applicationContext),
            authService = cloudServices.authService,
            emailDomainValidator = emailDomainValidator,
            deviceRegistryCoordinator = deviceRegistryCoordinator,
            trustedContactsCoordinator = contactsSyncCoordinator,
            appVersionDescription = formattedAppVersionDescription(
                shortVersion = getString(R.string.app_version_name),
                buildIdentifier = getString(R.string.app_build_hash)
            ),
            onLocalIdentityChanged = {
                homeViewModel.refreshIdentity()
                receiveViewModel.refreshLocalIdentity()
                trustListViewModel.loadPeers()
            }
        )
        activeSettingsViewModel = settingsViewModel
        var isAuthSheetVisible by mutableStateOf(false)
        val authViewModel = AuthViewModel(
            authService = cloudServices.authService,
            emailDomainValidator = emailDomainValidator,
            onAuthenticated = { _ ->
                isAuthSheetVisible = false
            }
        )

        lifecycleScope.launch {
            val savedProfile = userAccountStore.loadProfile(coreBridge.getLocalDisplayAlias())
            if (savedProfile.username.isNotBlank() && savedProfile.username != coreBridge.getLocalDisplayAlias()) {
                coreBridge.updateLocalAlias(savedProfile.username)
            }
            if (savedProfile.avatarEmoji.isNotBlank() && savedProfile.avatarEmoji != coreBridge.getLocalAvatarEmoji()) {
                coreBridge.updateLocalAvatarEmoji(savedProfile.avatarEmoji)
            }
            homeViewModel.refreshIdentity()
            receiveViewModel.refreshLocalIdentity()
            coreBridge.startBroadcasting()
        }

        setContent {
            val settingsUiState by settingsViewModel.uiState.collectAsState()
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
                enableEdgeToEdge(statusBarStyle = barStyle, navigationBarStyle = barStyle)
            }
            AirShipTheme(appearanceMode = settingsUiState.appearanceMode) {
                AirShipRootContent(
                    homeViewModel = homeViewModel,
                    sendViewModel = sendViewModel,
                    receiveViewModel = receiveViewModel,
                    trustListViewModel = trustListViewModel,
                    settingsViewModel = settingsViewModel,
                    authViewModel = authViewModel,
                    isAuthSheetVisible = isAuthSheetVisible,
                    onRequestSignIn = {
                        authViewModel.resetForm()
                        isAuthSheetVisible = true
                    },
                    onDismissAuthSheet = { isAuthSheetVisible = false }
                )
            }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val updatedResources = createConfigurationContext(newConfig).resources
        AirShipLocalization.bindResources(updatedResources)
        val primaryLocale = newConfig.locales.takeIf { !it.isEmpty }?.get(0)
        AirShipLocalization.updateAppLocale(primaryLocale)
    }

    override fun onResume() {
        super.onResume()
        syncConfiguredAppLocale(resources.configuration)
        activeSettingsViewModel?.verifyCloudSessionOnForeground()
        val bridge = activeBridge ?: return
        val shouldRestartFromBackground = wasStoppedInBackground
        wasStoppedInBackground = false
        lifecycleScope.launch {
            if (shouldRestartFromBackground) {
                bridge.startBroadcasting()
            } else {
                bridge.handleAppForegrounded()
            }
        }
    }

    override fun onStop() {
        super.onStop()
        if (isChangingConfigurations) return
        val bridge = activeBridge ?: return
        wasStoppedInBackground = true
        lifecycleScope.launch { bridge.stopBroadcasting() }
    }

    override fun onDestroy() {
        activeSettingsViewModel = null
        trustedContactsCoordinator?.stopObserving()
        trustedContactsCoordinator = null
        val bridge = activeBridge
        activeBridge = null
        if (bridge != null) {
            lifecycleScope.launch { bridge.stopBroadcasting() }
        }
        super.onDestroy()
    }

    private fun syncConfiguredAppLocale(configuration: Configuration) {
        AirShipLocalization.bindResources(resources)
        val primaryLocale = configuration.locales.takeIf { !it.isEmpty }?.get(0)
        AirShipLocalization.updateAppLocale(primaryLocale)
    }
}
