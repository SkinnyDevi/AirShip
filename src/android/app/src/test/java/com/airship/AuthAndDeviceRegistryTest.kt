package com.airship

import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.PeerBridgeModel
import com.airship.designsystem.AirShipFeedbackDefaults
import com.airship.designsystem.UiText
import com.skdvcsm.airship.R
import com.airship.features.auth.AccountDeviceRegistryCoordinator
import com.airship.features.auth.AuthError
import com.airship.features.auth.AuthMode
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthValidation
import com.airship.features.auth.AuthViewModel
import com.airship.features.auth.DeviceRegistryResult
import com.airship.features.auth.DnsMxResponseParser
import com.airship.features.auth.EmailDomainParser
import com.airship.features.auth.EmailDomainValidating
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.auth.InMemoryDeviceRegistry
import com.airship.features.auth.InMemoryTrustedContactsStore
import com.airship.features.auth.MxRecordInspector
import com.airship.features.auth.RegisteredDeviceRecord
import com.airship.features.auth.TrustedContactsSyncCoordinator
import com.airship.firebase.mapFirebaseAuthErrorCode
import com.airship.corebridge.BridgeResult
import com.airship.features.settings.InMemoryCloudUserAccountStore
import com.airship.features.settings.InMemoryUserAccountStore
import com.airship.features.settings.SettingsViewModel
import com.airship.features.trustlist.TrustListViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.first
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
    fun testCreateAccountCanSubmitRequiresAllValidationRulesAndMatchingPasswords() {
        val viewModel = AuthViewModel(authService = InMemoryAuthService())
        viewModel.selectMode(AuthMode.CreateAccount)

        viewModel.updateUsername("A")
        viewModel.updateEmail("bob@example.com")
        viewModel.updatePassword("Secret123!")
        viewModel.updateConfirmPassword("Secret123!")
        assertFalse(viewModel.uiState.value.canSubmit)

        viewModel.updateUsername("Bob")
        viewModel.updateEmail("invalid-email")
        assertFalse(viewModel.uiState.value.canSubmit)

        viewModel.updateEmail("bob@example.com")
        viewModel.updatePassword("secret123!")
        viewModel.updateConfirmPassword("secret123!")
        assertFalse(viewModel.uiState.value.canSubmit)

        viewModel.updatePassword("Secret123!")
        viewModel.updateConfirmPassword("Different123!")
        assertFalse(viewModel.uiState.value.canSubmit)

        viewModel.updateConfirmPassword("Secret123!")
        assertTrue(viewModel.uiState.value.canSubmit)
    }

    @Test
    fun testForgotPasswordViewModelValidatesEmailAndSendsResetLink() = runTest {
        val authService = InMemoryAuthService()
        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        authService.signOut()

        val authViewModel = AuthViewModel(authService = authService)
        authViewModel.updateEmail("  Cris@AirShip.App ")
        val forgotViewModel = authViewModel.makeForgotPasswordViewModel()
        assertEquals("Cris@AirShip.App", forgotViewModel.uiState.value.email)
        assertTrue(forgotViewModel.uiState.value.canSubmit)

        forgotViewModel.updateEmail("invalid-email")
        forgotViewModel.sendResetEmail()
        assertFalse(forgotViewModel.uiState.value.didSendResetEmail)
        assertNotNull(forgotViewModel.uiState.value.errorMessage)

        forgotViewModel.updateEmail("cris@airship.app")
        forgotViewModel.sendResetEmail()
        assertTrue(forgotViewModel.uiState.value.didSendResetEmail)
        assertNull(forgotViewModel.uiState.value.errorMessage)
        assertNotNull(forgotViewModel.uiState.value.statusMessage)
    }

    @Test
    fun testSettingsViewModelSendPasswordResetEmail() = runTest {
        val authService = InMemoryAuthService()
        val settingsViewModel = SettingsViewModel(
            coreBridge = MockCoreBridge(),
            userAccountStore = InMemoryUserAccountStore(),
            authService = authService
        )
        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")

        settingsViewModel.sendPasswordResetEmail()
        assertEquals(
            UiText.Resource(R.string.airship_password_reset_email_sent_to_str_2, "cris@airship.app"),
            settingsViewModel.uiState.value.feedbackMessage
        )
    }

    @Test
    fun testEmailDomainMxParserAndFirebaseErrorMapping() {
        assertEquals(
            AuthResult.Success("example.com"),
            EmailDomainParser.extractDomain("  Cris@Example.COM ")
        )
        assertEquals(
            AuthResult.Failure(AuthError.InvalidEmailFormat),
            EmailDomainParser.extractDomain("not-an-email")
        )

        // Valid MX rdata: 2-byte preference (10) + non-null exchange label (0x04 'mail' 0x00)
        val validMxRdata = byteArrayOf(0x00, 0x0A, 0x04, 'm'.code.toByte(), 'a'.code.toByte(), 'i'.code.toByte(), 'l'.code.toByte(), 0x00)
        assertTrue(MxRecordInspector.isValidMailExchangeRecord(validMxRdata))

        // RFC 7505 Null MX rdata: preference 0 + root label "." (0x00)
        val nullMxRdata = byteArrayOf(0x00, 0x00, 0x00, 0x00)
        assertFalse(MxRecordInspector.isValidMailExchangeRecord(nullMxRdata))

        // Minimal DNS response packet with 0 questions, 1 valid MX answer
        val validMxPacket = byteArrayOf(
            0x12, 0x34, 0x81.toByte(), 0x80.toByte(), // Header: standard response, rcode=0
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, // QD=0, AN=1
            0x00, // Name: root
            0x00, 0x0F, // Type: MX (15)
            0x00, 0x01, // Class: IN (1)
            0x00, 0x00, 0x00, 0x3C, // TTL
            0x00, validMxRdata.size.toByte()
        ) + validMxRdata
        assertEquals(AuthResult.Success(Unit), DnsMxResponseParser.parse(validMxPacket))

        // DNS response packet with NXDOMAIN (rcode = 3)
        val nxDomainPacket = byteArrayOf(
            0x12, 0x34, 0x81.toByte(), 0x83.toByte(),
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
        )
        assertEquals(AuthResult.Failure(AuthError.EmailDomainNotFound), DnsMxResponseParser.parse(nxDomainPacket))

        assertEquals(AuthError.AccountNotFound, mapFirebaseAuthErrorCode("ERROR_USER_NOT_FOUND", UiText.Plain("fallback")))
        assertEquals(AuthError.InvalidEmailFormat, mapFirebaseAuthErrorCode("ERROR_INVALID_EMAIL", UiText.Plain("fallback")))
        assertEquals(AuthError.EmailAlreadyInUse, mapFirebaseAuthErrorCode("ERROR_EMAIL_ALREADY_IN_USE", UiText.Plain("fallback")))
        assertEquals(AuthError.RequiresRecentLogin, mapFirebaseAuthErrorCode("ERROR_REQUIRES_RECENT_LOGIN", UiText.Plain("fallback")))
        assertEquals(AuthError.TooManyRequests, mapFirebaseAuthErrorCode("ERROR_TOO_MANY_REQUESTS", UiText.Plain("fallback")))
        assertEquals(AuthError.NetworkUnavailable, mapFirebaseAuthErrorCode("ERROR_NETWORK_REQUEST_FAILED", UiText.Plain("fallback")))
    }

    @Test
    fun testEmailDomainValidatorRejectsInvalidDomainInAuthAndForgotPasswordFlows() = runTest {
        val rejectingValidator = object : EmailDomainValidating {
            override suspend fun ensureDomainCanReceiveEmail(normalizedEmail: String): AuthResult<Unit> =
                AuthResult.Failure(AuthError.EmailDomainNotFound)
        }
        val authService = InMemoryAuthService()
        val authViewModel = AuthViewModel(
            authService = authService,
            emailDomainValidator = rejectingValidator
        )

        authViewModel.selectMode(AuthMode.CreateAccount)
        authViewModel.updateUsername("Cris")
        authViewModel.updateEmail("cris@nonexistent.invalid")
        authViewModel.updatePassword("StrongPass1!")
        authViewModel.updateConfirmPassword("StrongPass1!")
        authViewModel.submit()

        assertFalse(authService.currentSession.isAuthenticated)
        assertEquals(AuthError.EmailDomainNotFound.uiText, authViewModel.uiState.value.errorMessage)

        val forgotViewModel = authViewModel.makeForgotPasswordViewModel()
        forgotViewModel.sendResetEmail()
        assertFalse(forgotViewModel.uiState.value.didSendResetEmail)
        assertEquals(AuthError.EmailDomainNotFound.uiText, forgotViewModel.uiState.value.errorMessage)

        val signInMissingAccount = authService.signIn("missing@example.com", "StrongPass1!")
        assertEquals(AuthResult.Failure(AuthError.AccountNotFound), signInMissingAccount)
        val resetMissingAccount = authService.sendPasswordReset("missing@example.com")
        assertEquals(AuthResult.Failure(AuthError.AccountNotFound), resetMissingAccount)
    }

    @Test
    fun testAuthAndForgotPasswordDismissFeedbackAndDefaultDelay() = runTest {
        assertEquals(2_000L, AirShipFeedbackDefaults.AutoDismissDelayMs)

        val authService = InMemoryAuthService()
        val authViewModel = AuthViewModel(authService = authService)
        authViewModel.updateEmail("not-an-email")
        authViewModel.updatePassword("StrongPass1!")
        authViewModel.submit()
        assertNotNull(authViewModel.uiState.value.errorMessage)

        authViewModel.dismissFeedback()
        assertNull(authViewModel.uiState.value.errorMessage)
        assertNull(authViewModel.uiState.value.infoMessage)

        val forgotViewModel = authViewModel.makeForgotPasswordViewModel()
        forgotViewModel.sendResetEmail()
        assertNotNull(forgotViewModel.uiState.value.errorMessage)

        forgotViewModel.dismissFeedback()
        assertNull(forgotViewModel.uiState.value.errorMessage)
        assertNull(forgotViewModel.uiState.value.statusMessage)
    }

    @Test
    fun testDeviceRegistryCoordinatorSyncUnregisterAndDelete() = runTest {
        val mockBridge = MockCoreBridge(
            localUserNameId = "USER_ANDROID_1",
            localDisplayAlias = "Cris",
            localAvatarEmoji = "🚀",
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
        assertEquals("🚀", lookup.value?.avatarEmoji)
        assertEquals("Cris", lookup.value?.displayAlias)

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
                avatarEmoji = "🦊",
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

        viewModel.updateNewUserId("user_dir_99")
        viewModel.submitNewUser()
        val addedPeer = viewModel.uiState.value.peers.first { it.identifier == "USER_DIR_99" }
        assertEquals("Felix Cloud", addedPeer.displayAlias)
        assertEquals("iPhone 16 Pro", addedPeer.deviceName)
        assertEquals("🦊", addedPeer.avatarEmoji)
        assertEquals("c".repeat(64), addedPeer.fingerprintHex)
        assertTrue(addedPeer.isTrusted)
    }

    @Test
    fun testTrustListManualAddSurfacesDirectoryLookupErrorsWithoutAddingPlaceholder() = runTest {
        val authService = InMemoryAuthService()
        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        val registry = InMemoryDeviceRegistry().apply {
            simulatedLookupError = "network offline"
        }
        val mockBridge = MockCoreBridge(localUserNameId = "USER_ANDROID_1")
        val viewModel = TrustListViewModel(
            coreBridge = mockBridge,
            authSessionProvider = authService,
            peerDirectoryLookup = registry
        )

        viewModel.updateNewUserId("USER_DIR_BOB")
        viewModel.submitNewUser()

        assertTrue(viewModel.uiState.value.peers.isEmpty())
        assertEquals(UiText.Plain("network offline"), viewModel.uiState.value.errorMessage)
    }

    @Test
    fun testTrustListRefreshUpdatesSavedPeerProfileFromDirectoryWhileOfflineFromLan() = runTest {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        val authService = InMemoryAuthService()
        val registry = InMemoryDeviceRegistry()
        val contactsStore = InMemoryTrustedContactsStore()

        registry.registerDevice(
            uid = "uid-bob",
            record = RegisteredDeviceRecord(
                userNameId = "USER_DIR_BOB",
                deviceName = "Bob's iPhone 17",
                displayAlias = "Bob",
                avatarEmoji = "😊",
                fingerprintHex = "a".repeat(64),
                publicKeyBase64 = "pk_bob",
                platform = "ios",
                ownerUid = "uid-bob"
            )
        )

        authService.createAccount("alice@airship.app", "StrongPass1!", "Alice")
        val aliceUid = authService.currentSession.currentAccount?.uid.orEmpty()
        val mockBridge = MockCoreBridge(localUserNameId = "USER_ALICE")
        val contactsCoordinator = TrustedContactsSyncCoordinator(
            coreBridge = mockBridge,
            authSessionProvider = authService,
            trustedContactsStore = contactsStore
        )
        val viewModel = TrustListViewModel(
            coreBridge = mockBridge,
            authSessionProvider = authService,
            peerDirectoryLookup = registry,
            trustedContactsCoordinator = contactsCoordinator
        )

        viewModel.updateNewUserId("USER_DIR_BOB")
        viewModel.submitNewUser()
        assertEquals("Bob", viewModel.uiState.value.peers.first().displayAlias)
        assertEquals("😊", viewModel.uiState.value.peers.first().avatarEmoji)

        registry.registerDevice(
            uid = "uid-bob",
            record = RegisteredDeviceRecord(
                userNameId = "USER_DIR_BOB",
                deviceName = "Bob's iPhone 18 Pro",
                displayAlias = "Bob Updated",
                avatarEmoji = "🚀",
                fingerprintHex = "b".repeat(64),
                publicKeyBase64 = "pk_bob_2",
                platform = "ios",
                ownerUid = "uid-bob"
            )
        )

        viewModel.refreshPeers()
        testScheduler.advanceUntilIdle()

        val refreshedPeer = viewModel.uiState.value.peers.first { it.identifier == "USER_DIR_BOB" }
        assertEquals("Bob Updated", refreshedPeer.displayAlias)
        assertEquals("🚀", refreshedPeer.avatarEmoji)
        assertEquals("Bob's iPhone 18 Pro", refreshedPeer.deviceName)
        assertEquals("b".repeat(64), refreshedPeer.fingerprintHex)

        val syncedContacts = contactsStore.observeTrustedContacts(aliceUid).first()
        val syncedContact = syncedContacts.first { it.peerIdentifier == "USER_DIR_BOB" }
        assertEquals("Bob Updated", syncedContact.displayAlias)
        assertEquals("🚀", syncedContact.avatarEmoji)
        assertEquals("Bob's iPhone 18 Pro", syncedContact.deviceName)
        assertEquals("uid-bob", syncedContact.linkedUid)
    }

    @Test
    fun testSettingsViewModelSyncsAuthSessionAndDeviceRegistry() = runTest {
        val mockBridge = MockCoreBridge(
            localUserNameId = "USER_ANDROID_9",
            localDeviceName = "Pixel 9"
        )
        val authService = InMemoryAuthService()
        val registry = InMemoryDeviceRegistry()
        val contactsStore = InMemoryTrustedContactsStore()
        val coordinator = AccountDeviceRegistryCoordinator(mockBridge, registry)
        val contactsCoordinator = TrustedContactsSyncCoordinator(mockBridge, authService, contactsStore)
        val settingsViewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = InMemoryUserAccountStore(),
            authService = authService,
            deviceRegistryCoordinator = coordinator,
            trustedContactsCoordinator = contactsCoordinator
        )
        val trustListViewModel = TrustListViewModel(
            coreBridge = mockBridge,
            authSessionProvider = authService,
            trustedContactsCoordinator = contactsCoordinator
        )

        assertFalse(mockBridge.isAuthenticatedSession)
        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        assertTrue(mockBridge.isAuthenticatedSession)
        assertTrue(settingsViewModel.uiState.value.authSession.isAuthenticated)
        assertNotNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)

        trustListViewModel.updateNewUserId("USER_TRUSTED_1")
        trustListViewModel.submitNewUser()
        assertEquals(1, (mockBridge.listPeers() as BridgeResult.Success).value.size)

        settingsViewModel.changePassword("StrongPass1!", "NewStrong2!", "NewStrong2!")
        assertEquals(UiText.Resource(R.string.airship_password_updated), settingsViewModel.uiState.value.feedbackMessage)

        settingsViewModel.signOut()
        assertFalse(mockBridge.isAuthenticatedSession)
        assertNull((registry.lookupPeer("USER_ANDROID_9") as DeviceRegistryResult.Success).value)
        assertTrue((mockBridge.listPeers() as BridgeResult.Success).value.isEmpty())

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
        assertTrue((mockBridge.listPeers() as BridgeResult.Success).value.isEmpty())
    }

    @Test
    fun testTrustedContactsSyncAcrossDevicesAndRevokeOnSignOut() = runTest(UnconfinedTestDispatcher()) {
        val sharedCloudContacts = InMemoryTrustedContactsStore()
        val authService = InMemoryAuthService()

        val deviceABridge = MockCoreBridge(localUserNameId = "USER_DEVICE_A")
        val deviceBBridge = MockCoreBridge(localUserNameId = "USER_DEVICE_B")

        val coordinatorA = TrustedContactsSyncCoordinator(
            coreBridge = deviceABridge,
            authSessionProvider = authService,
            trustedContactsStore = sharedCloudContacts
        )
        val coordinatorB = TrustedContactsSyncCoordinator(
            coreBridge = deviceBBridge,
            authSessionProvider = authService,
            trustedContactsStore = sharedCloudContacts
        )
        coordinatorA.startObserving(backgroundScope)
        coordinatorB.startObserving(backgroundScope)

        val trustListA = TrustListViewModel(
            coreBridge = deviceABridge,
            authSessionProvider = authService,
            trustedContactsCoordinator = coordinatorA
        )

        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        testScheduler.advanceUntilIdle()
        trustListA.updateNewUserId("USER_FRIEND_1")
        trustListA.submitNewUser()
        testScheduler.advanceUntilIdle()

        val deviceBPeersAfterAdd = (deviceBBridge.listPeers() as BridgeResult.Success).value
        assertEquals(1, deviceBPeersAfterAdd.size)
        assertEquals("USER_FRIEND_1", deviceBPeersAfterAdd[0].identifier)
        assertTrue(deviceBPeersAfterAdd[0].isTrusted)

        authService.signOut()
        testScheduler.advanceUntilIdle()
        val deviceBPeersAfterSignOut = (deviceBBridge.listPeers() as BridgeResult.Success).value
        assertTrue(deviceBPeersAfterSignOut.isEmpty())

        authService.signIn("cris@airship.app", "StrongPass1!")
        testScheduler.advanceUntilIdle()
        val deviceBPeersAfterRelogin = (deviceBBridge.listPeers() as BridgeResult.Success).value
        assertEquals(1, deviceBPeersAfterRelogin.size)
        assertEquals("USER_FRIEND_1", deviceBPeersAfterRelogin[0].identifier)

        trustListA.toggleTrust(trustListA.uiState.value.peers.first())
        testScheduler.advanceUntilIdle()
        val deviceBPeersAfterRemove = (deviceBBridge.listPeers() as BridgeResult.Success).value
        assertTrue(deviceBPeersAfterRemove.isEmpty())

        coordinatorA.stopObserving()
        coordinatorB.stopObserving()
    }

    @Test
    fun testDeleteAccountAndRecreateAccountDoesNotKeepPreviousTrustedPeers() = runTest(UnconfinedTestDispatcher()) {
        val authService = InMemoryAuthService()
        val deviceRegistry = InMemoryDeviceRegistry()
        val contactsStore = InMemoryTrustedContactsStore()
        val mockBridge = MockCoreBridge(
            localUserNameId = "USER_ANDROID_1",
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "USER_NEARBY_1",
                    displayAlias = "Felix",
                    fingerprintHex = "a".repeat(64),
                    isTrusted = false,
                    isNearby = true,
                    isSaved = false
                )
            )
        )
        val deviceCoordinator = AccountDeviceRegistryCoordinator(mockBridge, deviceRegistry)
        val contactsCoordinator = TrustedContactsSyncCoordinator(mockBridge, authService, contactsStore)
        contactsCoordinator.startObserving(backgroundScope)

        val trustListViewModel = TrustListViewModel(
            coreBridge = mockBridge,
            authSessionProvider = authService,
            trustedContactsCoordinator = contactsCoordinator
        )
        val settingsViewModel = SettingsViewModel(
            coreBridge = mockBridge,
            userAccountStore = InMemoryUserAccountStore(),
            authService = authService,
            deviceRegistryCoordinator = deviceCoordinator,
            trustedContactsCoordinator = contactsCoordinator
        )

        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        testScheduler.advanceUntilIdle()

        trustListViewModel.toggleTrust(trustListViewModel.uiState.value.peers.first())
        testScheduler.advanceUntilIdle()
        assertTrue((mockBridge.listPeers() as BridgeResult.Success).value.first().isTrusted)

        settingsViewModel.deleteCloudAccount("StrongPass1!")
        testScheduler.advanceUntilIdle()
        assertFalse(authService.currentSession.isAuthenticated)
        assertTrue((mockBridge.listPeers() as BridgeResult.Success).value.none { it.isTrusted })

        authService.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        testScheduler.advanceUntilIdle()
        assertTrue((mockBridge.listPeers() as BridgeResult.Success).value.none { it.isTrusted })

        trustListViewModel.updateNewUserId("USER_ANDROID_1")
        trustListViewModel.requestAddUserConfirmation()
        assertNull(trustListViewModel.uiState.value.pendingConfirmation)
        assertNotNull(trustListViewModel.uiState.value.errorMessage)

        val currentUid = authService.currentSession.currentAccount?.uid.orEmpty()
        contactsStore.upsertTrustedContact(
            uid = currentUid,
            contact = com.airship.features.auth.TrustedContactRecord(
                peerIdentifier = "USER_ANDROID_1",
                displayAlias = "My Own Phone",
                fingerprintHex = "a".repeat(64),
                isTrusted = true
            )
        )
        testScheduler.advanceUntilIdle()
        assertTrue(trustListViewModel.uiState.value.filteredPeers.none { it.identifier == "USER_ANDROID_1" })

        contactsCoordinator.stopObserving()
    }

    @Test
    fun testRemoteAccountDeletionSignsOutOtherDevicesInRealTimeAndOnForeground() = runTest(UnconfinedTestDispatcher()) {
        val sharedCloudAccounts = InMemoryCloudUserAccountStore()
        val sharedDeviceRegistry = InMemoryDeviceRegistry()
        val sharedContactsStore = InMemoryTrustedContactsStore()

        val deviceBAuth = InMemoryAuthService()
        val deviceBBridge = MockCoreBridge(
            localUserNameId = "USER_DEVICE_B",
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "USER_TRUSTED_FRIEND",
                    displayAlias = "Friend",
                    fingerprintHex = "a".repeat(64),
                    isTrusted = true,
                    isSaved = true
                )
            )
        )
        val deviceBRegistryCoordinator = AccountDeviceRegistryCoordinator(deviceBBridge, sharedDeviceRegistry)
        val deviceBContactsCoordinator = TrustedContactsSyncCoordinator(
            coreBridge = deviceBBridge,
            authSessionProvider = deviceBAuth,
            trustedContactsStore = sharedContactsStore
        )
        val deviceBSettings = SettingsViewModel(
            coreBridge = deviceBBridge,
            userAccountStore = InMemoryUserAccountStore(),
            cloudUserAccountStore = sharedCloudAccounts,
            authService = deviceBAuth,
            deviceRegistryCoordinator = deviceBRegistryCoordinator,
            trustedContactsCoordinator = deviceBContactsCoordinator
        )

        deviceBAuth.createAccount("cris@airship.app", "StrongPass1!", "Cris")
        val activeUid = deviceBAuth.currentSession.currentAccount?.uid.orEmpty()
        assertTrue(deviceBSettings.uiState.value.authSession.isAuthenticated)
        assertTrue(deviceBBridge.isAuthenticatedSession)

        // Simulate Device A deleting the account document in Firestore
        sharedCloudAccounts.deleteAccountDocument(activeUid)
        testScheduler.advanceUntilIdle()

        assertFalse(deviceBAuth.currentSession.isAuthenticated)
        assertFalse(deviceBSettings.uiState.value.authSession.isAuthenticated)
        assertFalse(deviceBBridge.isAuthenticatedSession)
        assertTrue((deviceBBridge.listPeers() as BridgeResult.Success).value.none { it.isTrusted })
        assertEquals(
            UiText.Resource(R.string.airship_your_account_was_deleted_on_another_device),
            deviceBSettings.uiState.value.feedbackMessage
        )

        // Also verify foreground session check signs out if deleted while offline/backgrounded
        deviceBAuth.createAccount("cris2@airship.app", "StrongPass1!", "Cris 2")
        assertTrue(deviceBSettings.uiState.value.authSession.isAuthenticated)
        deviceBAuth.simulateRemoteAccountDeletion("cris2@airship.app")
        deviceBSettings.verifyCloudSessionOnForeground()
        testScheduler.advanceUntilIdle()

        assertFalse(deviceBAuth.currentSession.isAuthenticated)
        assertFalse(deviceBSettings.uiState.value.authSession.isAuthenticated)
        assertFalse(deviceBBridge.isAuthenticatedSession)
    }
}
