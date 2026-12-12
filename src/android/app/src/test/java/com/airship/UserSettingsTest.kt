package com.airship

import com.airship.corebridge.MockCoreBridge
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.settings.CloudUserAccountDefaults
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import com.airship.features.settings.InMemoryCloudUserAccountStore
import com.airship.features.settings.InMemoryUserAccountStore
import com.airship.features.settings.SettingsViewModel
import com.airship.features.settings.UserAccountDefaults
import com.airship.features.settings.UserAccountProfile
import com.airship.features.settings.ValidationOutcome
import com.airship.features.settings.formattedAppVersionDescription
import com.airship.features.settings.validateAccountEmail
import com.airship.features.settings.validateAccountUsername
import com.airship.features.settings.validateAvatarEmoji
import com.airship.features.settings.validateDeviceName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class UserSettingsTest {

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testUserAccountValidationRules() {
        assertTrue(validateAccountUsername("A") is ValidationOutcome.Invalid)
        assertTrue(validateAccountUsername("a".repeat(40)) is ValidationOutcome.Invalid)
        assertEquals(ValidationOutcome.Valid("Cristina"), validateAccountUsername("  Cristina  "))

        assertEquals(ValidationOutcome.Valid(""), validateAccountEmail("   "))
        assertTrue(validateAccountEmail("not-an-email") is ValidationOutcome.Invalid)
        assertEquals(ValidationOutcome.Valid("cris@airship.app"), validateAccountEmail(" cris@airship.app "))

        assertTrue(validateAvatarEmoji(" ") is ValidationOutcome.Invalid)
        assertEquals(ValidationOutcome.Valid("🌊"), validateAvatarEmoji("🌊"))

        assertTrue(validateDeviceName("   ") is ValidationOutcome.Invalid)
        assertTrue(validateDeviceName("a".repeat(65)) is ValidationOutcome.Invalid)
        assertTrue(validateDeviceName("🚀".repeat(17)) is ValidationOutcome.Invalid)
        assertEquals(ValidationOutcome.Valid("Pixel 9"), validateDeviceName("  Pixel 9  "))
    }

    @Test
    fun testAppVersionDescriptionFormatting() {
        assertEquals("AirShip v1.0.0", formattedAppVersionDescription(null, null))
        assertEquals("AirShip v1.2.3", formattedAppVersionDescription("1.2.3", ""))
        assertEquals("AirShip v1.2.3 (abc1234)", formattedAppVersionDescription("1.2.3", "abc1234"))
    }

    @Test
    fun testUpdateProfileAndDeleteLocalAccountRegeneratesIdentity() = runTest {
        val mockBridge = MockCoreBridge()
        val accountStore = InMemoryUserAccountStore()
        val viewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = accountStore,
            appVersionDescription = formattedAppVersionDescription("1.0.0", "299f318")
        )

        viewModel.updateUsername("Cristina")
        viewModel.updateEmail("cris@airship.app")
        viewModel.selectAvatarEmoji("🌊")

        assertEquals("Cristina", viewModel.uiState.value.profile.username)
        assertEquals("cris@airship.app", viewModel.uiState.value.profile.email)
        assertEquals("🌊", viewModel.uiState.value.profile.avatarEmoji)
        assertEquals("AirShip v1.0.0 (299f318)", viewModel.uiState.value.appVersionDescription)

        val previousFingerprint = viewModel.uiState.value.certificateFingerprint
        viewModel.deleteLocalAccount()

        assertNotEquals(previousFingerprint, viewModel.uiState.value.certificateFingerprint)
        assertEquals("", viewModel.uiState.value.profile.email)
        assertEquals(UserAccountDefaults.DefaultAvatarEmoji, viewModel.uiState.value.profile.avatarEmoji)
    }

    @Test
    fun testUpdateDeviceNamePersistsToBridgeAndUpdatesUiState() = runTest {
        val mockBridge = MockCoreBridge(localDeviceName = "Pixel 8")
        val viewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = InMemoryUserAccountStore()
        )

        assertEquals("Pixel 8", viewModel.uiState.value.deviceName)

        viewModel.updateDeviceName("   ")
        assertEquals("Pixel 8", viewModel.uiState.value.deviceName)
        assertEquals(UiText.Resource(R.string.airship_device_name_cannot_be_empty), viewModel.uiState.value.feedbackMessage)

        viewModel.updateDeviceName("  Cris's Pixel 9  ")
        assertEquals("Cris's Pixel 9", viewModel.uiState.value.deviceName)
        assertEquals("Cris's Pixel 9", mockBridge.getLocalDeviceName())
        assertEquals(UiText.Resource(R.string.airship_device_name_saved), viewModel.uiState.value.feedbackMessage)
    }

    @Test
    fun testSignedInBootstrapsUpdatesAndDeletesCloudUserProfile() = runTest {
        val mockBridge = MockCoreBridge(localDisplayAlias = "PixelPeer")
        val localStore = InMemoryUserAccountStore()
        val cloudStore = InMemoryCloudUserAccountStore()
        val authService = InMemoryAuthService()
        val viewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = localStore,
            cloudUserAccountStore = cloudStore,
            authService = authService
        )

        authService.createAccount("Cris@AirShip.App", "StrongPass1!", "Cristina")
        val signedInUid = authService.currentSession.currentAccount?.uid.orEmpty()

        val bootstrapped = cloudStore.storedProfile(signedInUid)
        assertEquals("Cristina", bootstrapped?.username)
        assertEquals("cris@airship.app", bootstrapped?.email)
        assertEquals(CloudUserAccountDefaults.DefaultAvatarEmoji, bootstrapped?.avatarEmoji)
        assertEquals("Cristina", mockBridge.getLocalDisplayAlias())
        assertEquals(CloudUserAccountDefaults.DefaultAvatarEmoji, mockBridge.getLocalAvatarEmoji())

        viewModel.updateUsername("CrisUpdated")
        viewModel.selectAvatarEmoji("🦊")

        val updated = cloudStore.storedProfile(signedInUid)
        assertEquals("CrisUpdated", updated?.username)
        assertEquals("🦊", updated?.avatarEmoji)

        viewModel.deleteCloudAccount("StrongPass1!")
        assertNull(cloudStore.storedProfile(signedInUid))
    }

    @Test
    fun testSignInLoadsExistingCloudProfileWithoutOverwriting() = runTest {
        val mockBridge = MockCoreBridge(localDisplayAlias = "LocalAndroid")
        val authService = InMemoryAuthService()
        authService.createAccount("ios@airship.app", "StrongPass1!", "OldAuthName")
        val uid = authService.currentSession.currentAccount?.uid.orEmpty()
        authService.signOut()

        val cloudStore = InMemoryCloudUserAccountStore(
            initialProfiles = mapOf(
                uid to UserAccountProfile(
                    username = "AuthoritativeIosName",
                    email = "ios@airship.app",
                    avatarEmoji = "🛰️"
                )
            )
        )
        val viewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = InMemoryUserAccountStore(),
            cloudUserAccountStore = cloudStore,
            authService = authService
        )

        authService.signIn("ios@airship.app", "StrongPass1!")

        assertEquals("AuthoritativeIosName", viewModel.uiState.value.profile.username)
        assertEquals("🛰️", viewModel.uiState.value.profile.avatarEmoji)
        assertEquals("AuthoritativeIosName", mockBridge.getLocalDisplayAlias())
        assertEquals("🛰️", mockBridge.getLocalAvatarEmoji())
        assertEquals("AuthoritativeIosName", cloudStore.storedProfile(uid)?.username)
    }
}
