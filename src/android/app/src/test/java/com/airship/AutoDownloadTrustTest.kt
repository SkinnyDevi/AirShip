package com.airship

import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.PeerBridgeModel
import com.airship.features.auth.AuthSessionState
import com.airship.features.auth.AuthenticatedAccount
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.receive.ReceiveScreenStatus
import com.airship.features.receive.ReceiveViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AutoDownloadTrustTest {

    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun makeSamplePeer(
        id: String = "USER_TRUSTED",
        alias: String = "Alice Phone",
        fingerprintChar: String = "1",
        isTrusted: Boolean
    ): PeerBridgeModel = PeerBridgeModel(
        identifier = id,
        displayAlias = alias,
        fingerprintHex = fingerprintChar.repeat(64),
        isTrusted = isTrusted
    )

    private fun makeSampleOffer(
        packageId: String = "pkg-1",
        senderId: String = "USER_TRUSTED",
        senderAlias: String = "Alice Phone",
        fingerprintHex: String = "1".repeat(64)
    ): IncomingPackageBridgeModel = IncomingPackageBridgeModel(
        packageId = packageId,
        senderAlias = senderAlias,
        items = listOf(
            IncomingItemBridgeModel(
                identifier = "item-1",
                name = "Photo.jpg",
                byteSize = 1024L,
                mimeType = "image/jpeg",
                isTextSnippet = false,
                sha256Hex = "a".repeat(64)
            )
        ),
        senderIdentifier = senderId,
        senderFingerprintHex = fingerprintHex
    )

    @Test
    fun testSignedOutIncomingOfferFromTrustedPeerRequiresManualApproval() = runTest {
        val trustedPeer = makeSamplePeer(isTrusted = true)
        val bridge = MockCoreBridge(initialPeers = listOf(trustedPeer))
        val authService = InMemoryAuthService(initialSession = AuthSessionState.SignedOut)
        val viewModel = ReceiveViewModel(coreBridge = bridge, authSessionProvider = authService)
        viewModel.startObserving()

        bridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(makeSampleOffer()))

        val status = viewModel.uiState.value.screenStatus
        assertTrue("Expected PackageReceived while signed out, got $status", status is ReceiveScreenStatus.PackageReceived)
        assertEquals(1, (status as ReceiveScreenStatus.PackageReceived).items.size)
        assertTrue(viewModel.uiState.value.savedItems.isEmpty())
    }

    @Test
    fun testSignedInIncomingOfferFromTrustedPeerAutoDownloadsImmediately() = runTest {
        val trustedPeer = makeSamplePeer(isTrusted = true)
        val bridge = MockCoreBridge(initialPeers = listOf(trustedPeer))
        val account = AuthenticatedAccount(uid = "uid-1", email = "alice@example.com")
        val authService = InMemoryAuthService(initialSession = AuthSessionState.SignedIn(account))
        val viewModel = ReceiveViewModel(coreBridge = bridge, authSessionProvider = authService)
        viewModel.startObserving()

        bridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(makeSampleOffer()))

        assertEquals(ReceiveScreenStatus.Completed, viewModel.uiState.value.screenStatus)
        assertEquals("Alice Phone", viewModel.uiState.value.senderAlias)
        assertEquals(1, viewModel.uiState.value.savedItems.size)
        assertEquals(true, viewModel.uiState.value.savedItems.first().isDownloaded)
    }

    @Test
    fun testSignedInIncomingOfferFromUntrustedOrMismatchedFingerprintRequiresManualApproval() = runTest {
        val untrustedPeer = makeSamplePeer(
            id = "USER_UNTRUSTED",
            alias = "Bob",
            fingerprintChar = "1",
            isTrusted = false
        )
        val trustedPeer = makeSamplePeer(
            id = "USER_TRUSTED",
            alias = "Alice",
            fingerprintChar = "2",
            isTrusted = true
        )
        val bridge = MockCoreBridge(initialPeers = listOf(untrustedPeer, trustedPeer))
        val account = AuthenticatedAccount(uid = "uid-1", email = "alice@example.com")
        val authService = InMemoryAuthService(initialSession = AuthSessionState.SignedIn(account))
        val viewModel = ReceiveViewModel(coreBridge = bridge, authSessionProvider = authService)
        viewModel.startObserving()

        bridge.emitIncomingEvent(
            IncomingPackageEvent.OfferReceived(
                makeSampleOffer(
                    packageId = "pkg-untrusted",
                    senderId = "USER_UNTRUSTED",
                    fingerprintHex = "1".repeat(64)
                )
            )
        )
        assertTrue(
            "Expected manual approval for untrusted peer",
            viewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived
        )

        bridge.emitIncomingEvent(
            IncomingPackageEvent.OfferReceived(
                makeSampleOffer(
                    packageId = "pkg-spoofed",
                    senderId = "USER_TRUSTED",
                    fingerprintHex = "9".repeat(64)
                )
            )
        )
        assertTrue(
            "Expected manual approval when fingerprint does not match trusted peer",
            viewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived
        )
    }

    @Test
    fun testSignOutPreventsSubsequentAutoDownload() = runTest {
        val trustedPeer = makeSamplePeer(isTrusted = true)
        val bridge = MockCoreBridge(initialPeers = listOf(trustedPeer))
        val account = AuthenticatedAccount(uid = "uid-alice", email = "alice@example.com")
        val authService = InMemoryAuthService(initialSession = AuthSessionState.SignedIn(account))
        val viewModel = ReceiveViewModel(coreBridge = bridge, authSessionProvider = authService)
        viewModel.startObserving()

        authService.signOut()
        bridge.emitIncomingEvent(IncomingPackageEvent.OfferReceived(makeSampleOffer(packageId = "pkg-after-signout")))

        assertTrue(
            "Expected manual approval after sign out",
            viewModel.uiState.value.screenStatus is ReceiveScreenStatus.PackageReceived
        )
        assertTrue(viewModel.uiState.value.savedItems.isEmpty())
    }
}
