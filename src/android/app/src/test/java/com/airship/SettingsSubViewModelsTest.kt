package com.airship

import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.rustcore.RustAirShipCoreFacade
import com.airship.designsystem.AppearanceMode
import com.airship.domain.port.userprofile.UserProfilePort
import com.airship.domain.usecase.DeleteAccountUseCase
import com.airship.domain.usecase.SignOutUseCase
import com.airship.domain.usecase.UpdateUserProfileUseCase
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.settings.InMemoryAppearancePreferencesStore
import com.airship.features.settings.MockPermissionInspector
import com.airship.features.settings.UserAccountProfile
import com.airship.features.settings.viewmodel.AppearanceSettingsViewModel
import com.airship.features.settings.viewmodel.LocalNetworkDiscoveryViewModel
import com.airship.features.settings.viewmodel.PermissionsViewModel
import com.airship.features.settings.viewmodel.SettingsRootViewModel
import com.airship.features.settings.viewmodel.UserSettingsViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class FakeSettingsUserProfilePort(
    initial: UserAccountProfile = UserAccountProfile(username = "Cris", avatarEmoji = "🦊")
) : UserProfilePort {
    var current: UserAccountProfile = initial

    override suspend fun fetchCurrentProfile(): UserAccountProfile = current

    override suspend fun updateUsername(updatedUsername: String): UserAccountProfile {
        current = current.copy(username = updatedUsername)
        return current
    }

    override suspend fun updateAvatarEmoji(updatedEmoji: String): UserAccountProfile {
        current = current.copy(avatarEmoji = updatedEmoji)
        return current
    }

    override suspend fun deleteAccount() {
        current = UserAccountProfile(username = "Guest", avatarEmoji = "🚀")
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class SettingsSubViewModelsTest {

    private val testDispatcher = StandardTestDispatcher()

    @Before
    fun setUp() {
        Dispatchers.setMain(testDispatcher)
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun `appearance settings viewmodel loads and persists selected mode`() {
        val store = InMemoryAppearancePreferencesStore(AppearanceMode.Dark)
        val vm = AppearanceSettingsViewModel(store)

        assertEquals(AppearanceMode.Dark, vm.uiState.value.appearanceMode)
        vm.selectAppearanceMode(AppearanceMode.Light)
        assertEquals(AppearanceMode.Light, vm.uiState.value.appearanceMode)
        assertEquals(AppearanceMode.Light, store.loadAppearanceMode())
    }

    @Test
    fun `permissions viewmodel inspects permissions using current network state`() {
        val facade = RustAirShipCoreFacade(MockCoreBridge(initialNetworkState = NetworkInterfaceState.Active))
        val vm = PermissionsViewModel(
            permissionInspector = MockPermissionInspector(),
            networkTransport = facade
        )

        assertTrue(vm.uiState.value.permissionItems.isNotEmpty())
        vm.refreshPermissions()
        assertTrue(vm.uiState.value.permissionItems.isNotEmpty())
    }

    @Test
    fun `local network discovery viewmodel observes state and restarts discovery`() = runTest(testDispatcher) {
        val mockBridge = MockCoreBridge(initialNetworkState = NetworkInterfaceState.Stopped)
        val facade = RustAirShipCoreFacade(mockBridge)
        val vm = LocalNetworkDiscoveryViewModel(
            networkTransport = facade,
            identityPort = facade
        )

        vm.restartNetworkDiscovery()
        advanceUntilIdle()

        assertEquals(1, mockBridge.recoverNetworkCallCount)
        assertEquals(NetworkInterfaceState.Active, vm.uiState.value.networkState)
        assertFalse(vm.uiState.value.isRestarting)
    }

    @Test
    fun `user settings viewmodel updates profile and signs out via pure use cases`() = runTest(testDispatcher) {
        val facade = RustAirShipCoreFacade(MockCoreBridge(localDisplayAlias = "Cris"))
        val auth = InMemoryAuthService()
        auth.createAccount("cris@example.com", "StrongPass1!", "Cris")
        val profilePort = FakeSettingsUserProfilePort(UserAccountProfile(username = "Cris", avatarEmoji = "🦊"))
        val updateUseCase = UpdateUserProfileUseCase(profilePort, facade)
        val signOutUseCase = SignOutUseCase(facade, auth)
        val deleteUseCase = DeleteAccountUseCase(facade, facade, profilePort, auth)

        val vm = UserSettingsViewModel(
            identityPort = facade,
            authSessionProvider = auth,
            updateUserProfileUseCase = updateUseCase,
            signOutUseCase = signOutUseCase,
            deleteAccountUseCase = deleteUseCase
        )

        vm.updateUsername("CrisNew")
        advanceUntilIdle()
        assertEquals("CrisNew", vm.uiState.value.profile.username)
        assertEquals("CrisNew", facade.currentIdentity().displayAlias)

        vm.signOut()
        advanceUntilIdle()
        assertFalse(auth.currentSession.isAuthenticated)
    }

    @Test
    fun `settings root viewmodel exposes app version and auth session`() {
        val auth = InMemoryAuthService()
        val vm = SettingsRootViewModel(
            authSessionProvider = auth,
            appVersionDescription = "AirShip v1.0.0 (abc123)"
        )

        assertEquals("AirShip v1.0.0 (abc123)", vm.uiState.value.appVersionDescription)
        assertFalse(vm.uiState.value.authSession.isAuthenticated)
    }
}
