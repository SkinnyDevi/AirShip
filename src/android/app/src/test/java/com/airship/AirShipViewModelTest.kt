package com.airship

import com.airship.corebridge.BridgeResult
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.NetworkInterfaceRecoveryWorker
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.NetworkRecoveryPolicy
import com.airship.corebridge.NetworkRecoveryTransport
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferCancellationConstants
import com.airship.corebridge.TransferProgressPhase
import com.airship.corebridge.computeRecoveryDelayMillis
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import com.airship.designsystem.AirShipSnackbarTone
import com.airship.designsystem.AirShipSnackbarVisuals
import com.airship.designsystem.AppNavigationTab
import com.airship.designsystem.AppearanceMode
import com.airship.designsystem.ResolvedAppearanceScheme
import com.airship.designsystem.orbitalPeerOffset
import com.airship.designsystem.radarPeerDisplayLabel
import com.airship.designsystem.resolveAppearanceScheme
import com.airship.designsystem.resolveNavigationTab
import com.airship.designsystem.sonarPulseProgress
import com.airship.features.receive.ReceiveScreenStatus
import com.airship.features.receive.ReceiveViewModel
import com.airship.features.receive.ReceivedItem
import com.airship.features.send.SendTransferStatus
import com.airship.features.send.SendViewModel
import com.airship.features.send.formatReadyToSendSummary
import com.airship.features.send.formatSendActionTitle
import com.airship.features.send.formatStagedByteSize
import com.airship.features.settings.InMemoryAppearancePreferencesStore
import com.airship.features.settings.InMemoryUserAccountStore
import com.airship.features.settings.MockPermissionInspector
import com.airship.features.settings.SettingsDestination
import com.airship.features.settings.SettingsViewModel
import com.airship.features.settings.ValidationOutcome
import com.airship.features.settings.formattedAppVersionDescription
import com.airship.features.settings.validateAccountEmail
import com.airship.features.settings.validateAccountUsername
import com.airship.features.trustlist.TrustListConfirmationAction
import com.airship.features.trustlist.TrustListViewModel
import com.airship.features.trustlist.shouldUseCompactNearbyBadge
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.util.Locale

@OptIn(ExperimentalCoroutinesApi::class)
class AirShipViewModelTest {

    private lateinit var mockBridge: MockCoreBridge

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        mockBridge = MockCoreBridge(
            localUserNameId = "TEST_ANDROID_DEVICE",
            localFingerprint = "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789",
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "USER_BOB",
                    displayAlias = "Bob Phone",
                    fingerprintHex = "0".repeat(64),
                    isTrusted = false
                )
            )
        )
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    // -------------------------------------------------------------------------
    // Send ViewModel: Empty -> Staged -> Sending -> Completed
    // -------------------------------------------------------------------------

    @Test
    fun testSendWorkflowTransitions() {
        val viewModel = SendViewModel(mockBridge)
        assertEquals(SendTransferStatus.Empty, viewModel.uiState.value.transferStatus)
        assertTrue(viewModel.uiState.value.stagedItems.isEmpty())

        // Stage attachment
        viewModel.addPhoto("vacation.png", 2048)
        assertEquals(SendTransferStatus.Staged, viewModel.uiState.value.transferStatus)
        assertEquals(1, viewModel.uiState.value.stagedItems.size)

        // Dispatch package
        viewModel.dispatchPackage("USER_BOB")
        assertEquals(SendTransferStatus.Completed, viewModel.uiState.value.transferStatus)

        // Removal transitions back to Empty
        val itemId = viewModel.uiState.value.stagedItems[0].identifier
        viewModel.removeItem(itemId)
        assertEquals(SendTransferStatus.Empty, viewModel.uiState.value.transferStatus)
        assertTrue(viewModel.uiState.value.stagedItems.isEmpty())
    }

    // -------------------------------------------------------------------------
    // Receive ViewModel: Waiting -> Package Received -> Downloading
    // -------------------------------------------------------------------------

    @Test
    fun testReceiveWorkflowTransitions() {
        val viewModel = ReceiveViewModel(mockBridge)
        assertEquals(ReceiveScreenStatus.Waiting, viewModel.uiState.value.screenStatus)

        val item = ReceivedItem("pkg_item_1", "notes.txt", 1024)
        viewModel.simulateIncomingPackage(listOf(item))

        val status = viewModel.uiState.value.screenStatus
        assertTrue(status is ReceiveScreenStatus.PackageReceived)

        viewModel.downloadSingleItem("pkg_item_1")
        val updatedStatus = viewModel.uiState.value.screenStatus as ReceiveScreenStatus.PackageReceived
        assertTrue(updatedStatus.items[0].isDownloaded)

        viewModel.downloadAllItems()
        assertEquals(ReceiveScreenStatus.Completed, viewModel.uiState.value.screenStatus)
    }

    // -------------------------------------------------------------------------
    // Trust List ViewModel: Toggle & Query
    // -------------------------------------------------------------------------

    @Test
    fun testTrustListManagement() = runTest {
        val viewModel = TrustListViewModel(mockBridge)
        viewModel.loadPeers()

        assertEquals(1, viewModel.uiState.value.peers.size)
        assertFalse(viewModel.uiState.value.peers[0].isTrusted)

        viewModel.toggleTrust(viewModel.uiState.value.peers[0])
        viewModel.loadPeers()
        assertTrue(viewModel.uiState.value.peers[0].isTrusted)

        viewModel.updateSearchQuery("Bob")
        assertEquals(1, viewModel.uiState.value.filteredPeers.size)

        viewModel.updateSearchQuery("Unknown")
        assertEquals(0, viewModel.uiState.value.filteredPeers.size)

        viewModel.updateSearchQuery("")
        val trustedPeer = viewModel.uiState.value.peers[0]
        viewModel.requestToggleTrustConfirmation(trustedPeer)
        val pendingToggle = viewModel.uiState.value.pendingConfirmation
        assertTrue(pendingToggle is TrustListConfirmationAction.ToggleTrust)
        assertTrue(pendingToggle?.isDestructive == true)

        viewModel.confirmPendingAction()
        assertEquals(null, viewModel.uiState.value.pendingConfirmation)
        assertEquals(0, viewModel.uiState.value.peers.size)

        viewModel.updateNewUserId("USER_NEW_TRUSTED")
        viewModel.requestAddUserConfirmation()
        val pendingAdd = viewModel.uiState.value.pendingConfirmation
        assertTrue(pendingAdd is TrustListConfirmationAction.AddUser)
        viewModel.confirmPendingAction()
        assertEquals(1, viewModel.uiState.value.peers.size)
        assertTrue(viewModel.uiState.value.peers[0].isTrusted)
        assertEquals("USER_NEW_TRUSTED", viewModel.uiState.value.peers[0].displayAlias)

        assertTrue(shouldUseCompactNearbyBadge(containerWidthDp = 320f, fontScale = 1.0f))
        assertTrue(shouldUseCompactNearbyBadge(containerWidthDp = 380f, fontScale = 1.0f))
        assertFalse(shouldUseCompactNearbyBadge(containerWidthDp = 460f, fontScale = 1.0f))
        assertTrue(shouldUseCompactNearbyBadge(containerWidthDp = 480f, fontScale = 1.2f))
    }

    @Test
    fun testSettingsFeedbackToneDistinguishesSuccessAndError() {
        val viewModel = SettingsViewModel(coreBridge = MockCoreBridge())
        val initialUsername = viewModel.uiState.value.profile.username
        viewModel.updateUsername("")
        assertEquals(AirShipSnackbarTone.Error, viewModel.uiState.value.feedbackTone)
        assertEquals(null, viewModel.uiState.value.undoAction)

        viewModel.updateUsername("Alice")
        assertEquals(AirShipSnackbarTone.Success, viewModel.uiState.value.feedbackTone)
        assertEquals("Alice", viewModel.uiState.value.profile.username)
        assertTrue(viewModel.uiState.value.undoAction != null)

        viewModel.undoLastChange()
        assertEquals(initialUsername, viewModel.uiState.value.profile.username)
        assertEquals(AirShipSnackbarTone.Info, viewModel.uiState.value.feedbackTone)
        assertEquals(null, viewModel.uiState.value.undoAction)

        val errorVisuals = AirShipSnackbarVisuals(message = "Failed", tone = AirShipSnackbarTone.Error)
        assertEquals(AirShipSnackbarTone.Error, errorVisuals.tone)
        assertTrue(errorVisuals.withDismissAction)
    }

    // -------------------------------------------------------------------------
    // FloatingBottomBar: Tab Scrubbing Offset Resolution
    // -------------------------------------------------------------------------

    @Test
    fun testResolveNavigationTabForHorizontalOffsets() {
        assertEquals(null, resolveNavigationTab(horizontalOffsetPx = 10f, totalBarWidthPx = 0f))
        assertEquals(AppNavigationTab.Transfer, resolveNavigationTab(horizontalOffsetPx = -20f, totalBarWidthPx = 300f))
        assertEquals(AppNavigationTab.Transfer, resolveNavigationTab(horizontalOffsetPx = 50f, totalBarWidthPx = 300f))
        assertEquals(AppNavigationTab.TrustList, resolveNavigationTab(horizontalOffsetPx = 150f, totalBarWidthPx = 300f))
        assertEquals(AppNavigationTab.Settings, resolveNavigationTab(horizontalOffsetPx = 250f, totalBarWidthPx = 300f))
        assertEquals(AppNavigationTab.Settings, resolveNavigationTab(horizontalOffsetPx = 450f, totalBarWidthPx = 300f))
    }

    // -------------------------------------------------------------------------
    // Send Components: Byte Size Formatting
    // -------------------------------------------------------------------------

    @Test
    fun testFormatStagedByteSize() {
        assertEquals("0 B", formatStagedByteSize(-10L))
        assertEquals("512 B", formatStagedByteSize(512L))
        assertEquals("2 KB", formatStagedByteSize(2048L))
        assertEquals("2.5 MB", formatStagedByteSize(2_621_440L))
        assertEquals(UiText.Resource(R.string.airship_send_1_item), formatSendActionTitle(1))
        assertEquals(UiText.Resource(R.string.airship_send_num_items, 3), formatSendActionTitle(3))
        assertEquals(UiText.Resource(R.string.airship_ready_to_send_1_item), formatReadyToSendSummary(1))
        assertEquals(UiText.Resource(R.string.airship_ready_to_send_num_items, 4), formatReadyToSendSummary(4))
    }

    @Test
    fun testSendAgainResetsTransferStateWhileKeepingStagedItems() = runTest {
        val sendViewModel = SendViewModel(mockBridge)
        sendViewModel.addTextSnippet("Hello AirShip")
        sendViewModel.dispatchPackage("USER_TARGET")
        assertEquals(SendTransferStatus.Completed, sendViewModel.uiState.value.transferStatus)

        sendViewModel.sendAgain()
        assertEquals(SendTransferStatus.Staged, sendViewModel.uiState.value.transferStatus)
        assertEquals(1, sendViewModel.uiState.value.stagedItems.size)
        assertNull(sendViewModel.uiState.value.transferProgress)
    }

    // -------------------------------------------------------------------------
    // PeerRadarView: Reconnection Labels, Orbital Geometry & Sonar Pulse
    // -------------------------------------------------------------------------

    @Test
    fun testRadarPeerDisplayLabelShowsLoadingOnUnresolvedAlias() {
        val resolved = PeerBridgeModel("USER_1", "Alice iPhone", "0".repeat(64), true)
        val blankAlias = PeerBridgeModel("USER_2", "   ", "0".repeat(64), false)
        val rawIdAlias = PeerBridgeModel("USER_3", "user_3", "0".repeat(64), false)

        assertEquals(UiText.Plain("Alice iPhone"), radarPeerDisplayLabel(resolved))
        assertEquals(UiText.Resource(R.string.airship_loading), radarPeerDisplayLabel(blankAlias))
        assertEquals(UiText.Resource(R.string.airship_loading), radarPeerDisplayLabel(rawIdAlias))
    }

    @Test
    fun testOrbitalPeerOffsetAndSonarPulseProgress() {
        val firstPeer = orbitalPeerOffset(peerIndex = 0, totalCount = 4, primaryRadiusDp = 100f)
        assertEquals(0f, firstPeer.horizontalDp, 0.1f)
        assertEquals(-100f, firstPeer.verticalDp, 0.1f)

        val overflowPeer = orbitalPeerOffset(
            peerIndex = 6,
            totalCount = 8,
            primaryRadiusDp = 100f,
            secondaryRadiusDp = 140f
        )
        val distance = kotlin.math.hypot(overflowPeer.horizontalDp.toDouble(), overflowPeer.verticalDp.toDouble())
        assertEquals(140.0, distance, 0.5)

        assertEquals(0.5, sonarPulseProgress(elapsedSeconds = 1.4, cycleDuration = 2.8, waveOffset = 0.0), 0.001)
        assertEquals(0.0, sonarPulseProgress(elapsedSeconds = 1.4, cycleDuration = 2.8, waveOffset = 0.5), 0.001)
    }

    // -------------------------------------------------------------------------
    // Appearance Theme: Auto, Light & Dark Resolution + Persistence
    // -------------------------------------------------------------------------

    @Test
    fun testAppearanceModeResolutionAndSettingsPersistence() {
        assertEquals(ResolvedAppearanceScheme.Dark, resolveAppearanceScheme(AppearanceMode.Auto, isSystemInDarkTheme = true))
        assertEquals(ResolvedAppearanceScheme.Light, resolveAppearanceScheme(AppearanceMode.Auto, isSystemInDarkTheme = false))
        assertEquals(ResolvedAppearanceScheme.Light, resolveAppearanceScheme(AppearanceMode.Light, isSystemInDarkTheme = true))
        assertEquals(ResolvedAppearanceScheme.Dark, resolveAppearanceScheme(AppearanceMode.Dark, isSystemInDarkTheme = false))
        assertEquals(AppearanceMode.Auto, AppearanceMode.fromStorageValue("unknown"))
        assertEquals(AppearanceMode.Light, AppearanceMode.fromStorageValue("light"))

        val store = InMemoryAppearancePreferencesStore(AppearanceMode.Auto)
        val settingsViewModel = SettingsViewModel(mockBridge, store)
        assertEquals(AppearanceMode.Auto, settingsViewModel.uiState.value.appearanceMode)

        settingsViewModel.selectAppearanceMode(AppearanceMode.Light)
        assertEquals(AppearanceMode.Light, settingsViewModel.uiState.value.appearanceMode)
        assertEquals(AppearanceMode.Light, store.loadAppearanceMode())
    }

    // -------------------------------------------------------------------------
    // Settings Redesign: Profile, Navigation, Permissions & App Version
    // -------------------------------------------------------------------------

    @Test
    fun testSettingsProfileNavigationAndVersionFormatting() = runTest {
        assertEquals("AirShip v1.0.0", formattedAppVersionDescription("1.0.0", null))
        assertEquals("AirShip v1.0.0 (304f2d4)", formattedAppVersionDescription("1.0.0", "304f2d4"))
        assertTrue(validateAccountUsername("A") is ValidationOutcome.Invalid)
        assertTrue(validateAccountEmail("bad-email") is ValidationOutcome.Invalid)
        assertTrue(validateAccountEmail("cris@airship.local") is ValidationOutcome.Valid)

        val settingsViewModel = SettingsViewModel(
            coreBridge = mockBridge,
            appearanceStore = InMemoryAppearancePreferencesStore(),
            userAccountStore = InMemoryUserAccountStore(),
            permissionInspector = MockPermissionInspector(),
            appVersionDescription = formattedAppVersionDescription("1.0.0", "304f2d4")
        )

        settingsViewModel.navigateTo(SettingsDestination.Permissions)
        settingsViewModel.navigateTo(SettingsDestination.LocalNetworkDiscovery)
        settingsViewModel.navigateBack()
        assertEquals(SettingsDestination.Permissions, settingsViewModel.uiState.value.destination)
        settingsViewModel.navigateBack()
        assertEquals(SettingsDestination.Root, settingsViewModel.uiState.value.destination)

        settingsViewModel.updateUsername("Cris Pixel")
        settingsViewModel.updateEmail("cris@airship.local")
        settingsViewModel.selectAvatarEmoji("🦊")
        assertEquals("Cris Pixel", settingsViewModel.uiState.value.profile.username)
        assertEquals("cris@airship.local", settingsViewModel.uiState.value.profile.email)
        assertEquals("🦊", settingsViewModel.uiState.value.profile.avatarEmoji)

        val previousFingerprint = settingsViewModel.uiState.value.certificateFingerprint
        settingsViewModel.deleteLocalAccount()
        assertTrue(settingsViewModel.uiState.value.certificateFingerprint != previousFingerprint)
        assertEquals("", settingsViewModel.uiState.value.profile.email)
    }

    // -------------------------------------------------------------------------
    // Transfer Cancellation: Sender -> Receiver Flow
    // -------------------------------------------------------------------------

    @Test
    fun testSenderCancellationResetsReceiverAndShowsAlert() = runTest {
        val receiveViewModel = ReceiveViewModel(mockBridge)
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_cancel_1",
            senderAlias = "Felix iPhone",
            items = listOf(IncomingItemBridgeModel("item_1", "photo.jpg", 2048L, "image/jpeg"))
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))
        assertTrue(receiveViewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived)

        mockBridge.emitIncomingEvent(
            IncomingPackageEvent.CancelledBySender(
                packageId = "pkg_cancel_1",
                reason = TransferCancellationConstants.WireCancelledBySenderMessage
            )
        )
        assertEquals(ReceiveScreenStatus.Waiting, receiveViewModel.uiState.value.screenStatus)
        assertEquals(null, receiveViewModel.uiState.value.activePackageId)
        assertEquals(
            TransferCancellationConstants.ReceiverCancelledBySenderAlert,
            receiveViewModel.uiState.value.cancellationAlertMessage
        )

        receiveViewModel.dismissCancellationAlert()
        assertEquals(null, receiveViewModel.uiState.value.cancellationAlertMessage)
    }

    @Test
    fun testSendViewModelCancelActiveTransferInvokesBridge() = runTest {
        val sendViewModel = SendViewModel(mockBridge)
        sendViewModel.addPhoto("sample.png", 1024L)
        sendViewModel.cancelActiveTransfer()

        assertEquals(1, mockBridge.cancelOutgoingTransferCallCount)
        assertEquals(SendTransferStatus.Staged, sendViewModel.uiState.value.transferStatus)
    }

    // -------------------------------------------------------------------------
    // Android Network Interface Recovery Worker
    // -------------------------------------------------------------------------

    @Test
    fun testNetworkRecoveryWorkerWifiLifecycleAndBackoff() = runTest {
        val policy = NetworkRecoveryPolicy(
            initialDelayMillis = 100L,
            maximumDelayMillis = 400L,
            maxConsecutiveAttempts = 3
        )
        assertEquals(100L, computeRecoveryDelayMillis(1, policy))
        assertEquals(200L, computeRecoveryDelayMillis(2, policy))
        assertEquals(400L, computeRecoveryDelayMillis(3, policy))
        assertEquals(400L, computeRecoveryDelayMillis(4, policy))

        var startCount = 0
        var stopCount = 0
        var shouldSucceed = true
        val fakeTransport = object : NetworkRecoveryTransport {
            override suspend fun startTransport(): BridgeResult<Unit> {
                startCount += 1
                return if (shouldSucceed) BridgeResult.Success(Unit) else BridgeResult.Failure("NSD error")
            }

            override suspend fun stopTransport() {
                stopCount += 1
            }
        }

        val worker = NetworkInterfaceRecoveryWorker(fakeTransport, backgroundScope, policy)
        worker.start()
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)

        // Wi-Fi lost -> WaitingForWifi (stops transport cleanly), then Wi-Fi returns -> Active
        worker.handleWifiLost()
        assertEquals(NetworkInterfaceState.WaitingForWifi, worker.stateFlow.value)
        worker.handleWifiAvailable()
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)

        // Wi-Fi IP/link change -> tears down and restarts cleanly
        val previousStops = stopCount
        worker.handleWifiLinkChanged()
        assertTrue(stopCount > previousStops)
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)

        // Recoverable NSD failure -> Reconnecting(1) -> recovers to Active after backoff
        worker.handleTransportFailure("NSD registration failed", isRecoverable = true)
        assertEquals(NetworkInterfaceState.Reconnecting(1), worker.stateFlow.value)
        advanceTimeBy(150L)
        assertEquals(NetworkInterfaceState.Active, worker.stateFlow.value)

        // Non-recoverable failure -> Failed without retrying
        shouldSucceed = false
        worker.handleTransportFailure("Missing Wi-Fi permission", isRecoverable = false)
        assertTrue(worker.stateFlow.value is NetworkInterfaceState.Failed)
        assertFalse(worker.stateFlow.value.isRecoverableFailure)
    }

    // -------------------------------------------------------------------------
    // Selective Download Preservation & Progress Reporting
    // -------------------------------------------------------------------------

    @Test
    fun testSelectiveSingleItemDownloadPreservesRemainingItemsUntilFinished() = runTest {
        val receiveViewModel = ReceiveViewModel(mockBridge)
        receiveViewModel.startObserving()

        val offer = IncomingPackageBridgeModel(
            packageId = "pkg_selective_1",
            senderAlias = "iPhone 16",
            items = listOf(
                IncomingItemBridgeModel("item_1", "photo.jpg", 2048L, "image/jpeg"),
                IncomingItemBridgeModel("item_2", "notes.txt", 128L, "text/plain", isTextSnippet = true, textContent = "Hi")
            )
        )
        mockBridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(offer))

        receiveViewModel.downloadSingleItem("item_1")
        val partialStatus = receiveViewModel.uiState.value.screenStatus as ReceiveScreenStatus.PackageReceived
        assertTrue(partialStatus.items[0].isDownloaded)
        assertFalse(partialStatus.items[1].isDownloaded)
        assertEquals("pkg_selective_1", receiveViewModel.uiState.value.activePackageId)
        assertEquals(0, mockBridge.finishIncomingPackageCallCount)

        receiveViewModel.downloadSingleItem("item_2")
        assertEquals(ReceiveScreenStatus.Completed, receiveViewModel.uiState.value.screenStatus)
        assertEquals(null, receiveViewModel.uiState.value.activePackageId)
        assertEquals(1, mockBridge.finishIncomingPackageCallCount)
    }

    @Test
    fun testSendViewModelTracksProgressAndInvokesIdentityCallbackInSettings() = runTest {
        val sendViewModel = SendViewModel(mockBridge)
        sendViewModel.addPhoto("sample.png", 1024L)
        sendViewModel.dispatchPackage("USER_BOB")
        assertEquals(TransferProgressPhase.Completed, sendViewModel.uiState.value.transferProgress?.phase)

        var identityRefreshCount = 0
        val settingsViewModel = SettingsViewModel(
            coreBridge = mockBridge,
            onLocalIdentityChanged = { identityRefreshCount += 1 }
        )
        settingsViewModel.updateUsername("Updated Pixel")
        settingsViewModel.resetCertificate()
        assertEquals(2, identityRefreshCount)
    }
}
