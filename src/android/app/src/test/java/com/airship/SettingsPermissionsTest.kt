package com.airship

import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.NetworkInterfaceState
import com.airship.features.settings.AppPermissionAction
import com.airship.features.settings.AppPermissionKind
import com.airship.features.settings.AppPermissionStatus
import com.airship.features.settings.MockPermissionInspector
import com.airship.features.settings.SettingsDestination
import com.airship.features.settings.SettingsViewModel
import com.airship.features.settings.buildLocalNetworkPermissionItem
import com.airship.features.settings.resolvePermissionAction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class SettingsPermissionsTest {

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testPermissionKindsExcludeNearbyWifiAndNotifications() {
        assertEquals(
            listOf(
                AppPermissionKind.Camera,
                AppPermissionKind.Files,
                AppPermissionKind.LocalNetworkDiscovery,
                AppPermissionKind.Language
            ),
            AppPermissionKind.entries
        )
        assertTrue(AppPermissionKind.Camera.showsStatusBadge)
        assertFalse(AppPermissionKind.Language.showsStatusBadge)
    }

    @Test
    fun testResolvePermissionActionMatchesStatus() {
        assertEquals(AppPermissionAction.None, resolvePermissionAction(AppPermissionKind.Camera, AppPermissionStatus.Authorized))
        assertEquals(AppPermissionAction.RequestAccess, resolvePermissionAction(AppPermissionKind.Camera, AppPermissionStatus.NotDetermined))
        assertEquals(AppPermissionAction.OpenSystemSettings, resolvePermissionAction(AppPermissionKind.Files, AppPermissionStatus.Denied))
        assertEquals(
            AppPermissionAction.OpenDetailView,
            resolvePermissionAction(AppPermissionKind.LocalNetworkDiscovery, AppPermissionStatus.Authorized)
        )
        assertEquals(
            AppPermissionAction.OpenSystemSettings,
            resolvePermissionAction(AppPermissionKind.Language, AppPermissionStatus.Authorized)
        )
    }

    @Test
    fun testLocalNetworkPermissionItemReflectsNetworkInterfaceState() {
        val activeItem = buildLocalNetworkPermissionItem(NetworkInterfaceState.Active)
        assertEquals(AppPermissionStatus.Authorized, activeItem.status)
        assertEquals(AppPermissionAction.OpenDetailView, activeItem.action)

        val waitingItem = buildLocalNetworkPermissionItem(NetworkInterfaceState.WaitingForWifi)
        assertEquals(AppPermissionStatus.NotDetermined, waitingItem.status)

        val failedItem = buildLocalNetworkPermissionItem(NetworkInterfaceState.Failed("NSD error", true))
        assertEquals(AppPermissionStatus.Denied, failedItem.status)
    }

    @Test
    fun testSettingsViewModelObservesLiveNetworkStateAndRecovers() = runTest {
        val mockBridge = MockCoreBridge(initialNetworkState = NetworkInterfaceState.WaitingForWifi)
        val viewModel = SettingsViewModel(
            coreBridge = mockBridge,
            permissionInspector = MockPermissionInspector()
        )
        viewModel.startObservingNetworkStatus()
        assertEquals(NetworkInterfaceState.WaitingForWifi, viewModel.uiState.value.networkState)

        viewModel.navigateTo(SettingsDestination.Permissions)
        viewModel.navigateTo(SettingsDestination.LocalNetworkDiscovery)
        assertEquals(SettingsDestination.LocalNetworkDiscovery, viewModel.uiState.value.destination)

        viewModel.restartLocalNetwork()
        assertEquals(1, mockBridge.recoverNetworkCallCount)
        assertEquals(NetworkInterfaceState.Active, viewModel.uiState.value.networkState)

        viewModel.navigateBack()
        assertEquals(SettingsDestination.Permissions, viewModel.uiState.value.destination)
        viewModel.navigateBack()
        assertEquals(SettingsDestination.Root, viewModel.uiState.value.destination)
    }
}
