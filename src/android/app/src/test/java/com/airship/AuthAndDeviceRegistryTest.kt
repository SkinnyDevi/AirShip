package com.airship

import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.PeerBridgeModel
import com.airship.features.auth.AccountDeviceRegistryCoordinator
import com.airship.features.auth.AuthError
import com.airship.features.auth.AuthMode
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthValidation
import com.airship.features.auth.AuthViewModel
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.auth.InMemoryDeviceRegistry
import com.airship.features.auth.RegisteredDeviceRecord
import com.airship.features.settings.InMemoryUserAccountStore
import com.airship.features.settings.SettingsViewModel
import com.airship.features.trustlist.TrustListViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AuthAndDeviceRegistryTest {

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testAuthPasswordAndEmailValidationPolicy() {
        assertTrue(AuthValidation.validateAuthEmail("  Cris@AirShip.App ") is AuthResult.Success)
        assertTrue(AuthValidation.validateAuthEmail("invalid-email") is AuthResult.Failure)

        assertTrue(AuthValidation.validateAuthPassword("Short1!") is AuthResult.Failure)
        assertEquals(
            AuthResult.Failure(AuthError.PasswordMissingUppercase),
            AuthValidation.validateAuthPassword("lowercase1!")
        )
        assertEquals(
            AuthResult.Failure(AuthError.PasswordMissingLowercase),
            AuthValidation.validateAuthPassword("UPPERCASE1!")
        )
        assertEquals(
            AuthResult.Failure(AuthError.PasswordMissingNumeric),
            AuthValidation.validateAuthPassword("NoNumbersHere!")
        )
        assertEquals(
            AuthResult.Failure(AuthError.PasswordMissingSpecialCharacter),
            AuthValidation.validateAuthPassword("NoSpecial123")
        )
        assertTrue(AuthValidation.validateAuthPassword("ValidPass1!") is AuthResult.Success)
        assertTrue(AuthValidation.evaluatePasswordRequirements("ValidPass1!").satisfiesAll)
    }

    @Test
    fun testAuthViewModelCreateAccountAndSignInFlow() = runTest {
        val authService = InMemoryAuthService()
        var authenticatedEmail: String? = null
        val viewModel = AuthViewModel(
            authService = authService,
            onAuthenticated = { authenticatedEmail = it.email }
        )

        viewModel.selectMode(AuthMode.CreateAccount)
        viewModel.updateUsername("Cristina")
        viewModel.updateEmail("cris@airship.app")
        viewModel.updatePassword("weak")
        viewModel.updateConfirmPassword("weak")
        viewModel.submit()
        assertNotNull(viewModel.uiState.value.errorMessage)
        assertFalse(authService.currentSession.isAuthenticated)

        viewModel.updatePassword("StrongPass1!")
        viewModel.updateConfirmPassword("StrongPass1!")
        viewModel.submit()
        assertNull(viewModel.uiState.value.errorMessage)
        assertTrue(authService.currentSession.isAuthenticated)
        assertEquals("cris@airship.app", authenticatedEmail)
    }

    @Test
    fun testDeviceRegistryCoordinatorSyncUnregisterAndDelete() = runTest {
        val mockBridge = MockCoreBridge(
            localUserNameId = "USER_ANDROID_1",
            localDisplayAlias = "Cris",
            localDeviceName = "Pixel 9"
        )
        val registry = InMemoryDeviceRegistry()
        val coordinator = AccountDeviceRegistryCoordinator(mockBridge, registry)

        registry.registerDevice(
            uid = "uid_1",
            record = RegisteredDeviceRecord(
                userNameId = "USER_IOS_2",
                deviceName = "iPhone 16",
                displayAlias = "Cris",
                fingerprintHex = "a".repeat(64),
                publicKeyBase64 = "ZmFrZQ==",
                platform = "ios",
                ownerUid = "uid_1"
            )
        )

        val syncResult = coordinator.syncCurrentDeviceForAccount("uid_1")
        assertTrue(syncResult is DeviceRegistryResult.Success)
        assertEquals(setOf("USER_IOS_2"), coordinator.ownAccountDeviceIds.value)

        val lookup = registry.lookupPeer("USER_ANDROID_1") as DeviceRegistryResult.Success
        assertEquals("Pixel 9", lookup.value?.deviceName)

        coordinator.unregisterCurrentDevice("uid_1")
        val afterSignOutLookup = registry.lookupPeer("USER_ANDROID_1") as DeviceRegistryResult.Success
        assertNull(afterSignOutLookup.value)
        assertTrue(coordinator.ownAccountDeviceIds.value.isEmpty())

        coordinator.deleteAllDevicesForAccount("uid_1")
        val afterDeleteLookup = registry.lookupPeer("USER_IOS_2") as DeviceRegistryResult.Success
        assertNull(afterDeleteLookup.value)
    }

    @Test
    fun testTrustListAuthGateAndPeerDirectoryLookup() = runTest {
        val mockBridge = MockCoreBridge(
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "USER_NEARBY",
                    displayAlias = "Felix",
                    fingerprintHex = "b".repeat(64),
                    isTrusted = false,
                    isNearby = true
                )
            )
        )
        val authService = InMemoryAuthService()
        val registry = InMemoryDeviceRegistry()
        registry.registerDevice(
            uid = "uid_remote",
            record = RegisteredDeviceRecord(
                userNameId = "USER_DIR_99",
                deviceName = "iPhone 16 Pro",
                displayAlias = "Felix Cloud",
                fingerprintHex = "c".repeat(64),
                publicKeyBase64 = "ZmFrZQ==",
                platform = "ios",
                ownerUid = "uid_remote"
            )
        )
        val viewModel = TrustListViewModel(
            coreBridge = mockBridge,
            authSessionProvider = authService,
            peerDirectoryLookup = registry
        )

        assertFalse(viewModel.uiState.value.isAuthenticated)
        viewModel.requestToggleTrustConfirmation(viewModel.uiState.value.peers[0])
        assertNull(viewModel.uiState.value.pendingConfirmation)

        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        assertTrue(viewModel.uiState.value.isAuthenticated)

        viewModel.updateNewUserId("USER_DIR_99")
        viewModel.submitNewUser()
        val addedPeer = viewModel.uiState.value.peers.first { it.identifier == "USER_DIR_99" }
        assertEquals("Felix Cloud", addedPeer.displayAlias)
        assertEquals("iPhone 16 Pro", addedPeer.deviceName)
        assertEquals("c".repeat(64), addedPeer.fingerprintHex)
        assertTrue(addedPeer.isTrusted)
    }

    @Test
    fun testSettingsViewModelSyncsAuthSessionAndDeviceRegistry() = runTest {
        val mockBridge = MockCoreBridge(
            localUserNameId = "USER_ANDROID_9",
            localDeviceName = "Pixel 9"
        )
        val authService = InMemoryAuthService()
        val registry = InMemoryDeviceRegistry()
        val coordinator = AccountDeviceRegistryCoordinator(mockBridge, registry)
        val settingsViewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = InMemoryUserAccountStore(),
            authService = authService,
            deviceRegistryCoordinator = coordinator
        )

        assertFalse(mockBridge.isAuthenticatedSession)
        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        assertTrue(mockBridge.isAuthenticatedSession)
        assertTrue(settingsViewModel.uiState.value.authSession.isAuthenticated)
        assertNotNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)

        settingsViewModel.changePassword("StrongPass1!", "NewStrong2!", "NewStrong2!")
        assertEquals("Password updated", settingsViewModel.uiState.value.feedbackMessage)

        settingsViewModel.signOut()
        assertFalse(mockBridge.isAuthenticatedSession)
        assertNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)

        authService.signIn("cris@airship.app", "NewStrong2!")
        assertTrue(mockBridge.isAuthenticatedSession)
        assertNotNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)

        settingsViewModel.deleteCloudAccount("WrongPass1!")
        assertTrue(settingsViewModel.uiState.value.authSession.isAuthenticated)
        assertNotNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)

        settingsViewModel.deleteCloudAccount("NewStrong2!")
        assertFalse(settingsViewModel.uiState.value.authSession.isAuthenticated)
        assertFalse(mockBridge.isAuthenticatedSession)
        assertNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)
    }
}
