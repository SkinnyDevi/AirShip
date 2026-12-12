package com.airship

import com.airship.corebridge.BridgeResult
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressPhase
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.formattedPeerSubtitle
import com.airship.corebridge.platform.DiscoveredLanPeer
import com.airship.corebridge.platform.ForegroundTransferGuarding
import com.airship.corebridge.platform.NsdPeerBrowsing
import com.airship.corebridge.platform.NsdPortAdvertising
import com.airship.corebridge.platform.ReceivedFileExporting
import com.airship.designsystem.UiText
import com.airship.corebridge.platform.isGenericFallbackDeviceName
import com.airship.corebridge.platform.resolveAndroidDeviceModelName
import com.airship.corebridge.platform.truncatedUtf8Prefix
import com.airship.designsystem.radarPeerDeviceLabel
import com.airship.corebridge.rustcore.RustAirShipCoreBridge
import com.airship.corebridge.rustcore.RustCoreControlling
import com.airship.corebridge.rustcore.RustDownloadedItem
import com.airship.corebridge.rustcore.mergeRustAndDiscoveredPeers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

private class FakeRustCoreController : RustCoreControlling {
    var identity = LocalDeviceIdentity(
        userNameId = "USER_AABBCCDD",
        displayAlias = "Pixel Test",
        fingerprintHex = "a".repeat(64)
    )
    var boundPort: Int? = null
    var incomingEventHandler: ((IncomingPackageEvent) -> Unit)? = null
    val storedPeers = mutableMapOf<String, PeerBridgeModel>()
    var sentTargetHost: String? = null
    var sentTargetPort: Int? = null
    var cancelCallCount = 0

    override fun getLocalIdentity(): LocalDeviceIdentity = identity

    override fun updateLocalAlias(updatedAlias: String): LocalDeviceIdentity {
        identity = identity.copy(displayAlias = updatedAlias)
        return identity
    }

    override fun updateLocalAvatarEmoji(updatedEmoji: String): LocalDeviceIdentity {
        identity = identity.copy(avatarEmoji = updatedEmoji)
        return identity
    }

    override fun updateLocalDeviceName(updatedDeviceName: String): LocalDeviceIdentity {
        identity = identity.copy(deviceName = updatedDeviceName)
        return identity
    }

    override fun resetLocalIdentity(defaultAlias: String): LocalDeviceIdentity {
        identity = identity.copy(
            userNameId = "USER_11223344",
            fingerprintHex = "b".repeat(64)
        )
        return identity
    }

    override fun setAuthenticatedSession(isAuthenticated: Boolean) = Unit

    override fun startListening(
        bindHost: String,
        port: Int,
        onEvent: (IncomingPackageEvent) -> Unit
    ): Int {
        boundPort = 54321
        incomingEventHandler = onEvent
        return 54321
    }

    override fun stopListening() {
        boundPort = null
    }

    override fun boundListeningPort(): Int? = boundPort

    override fun listAllPeers(): List<PeerBridgeModel> = storedPeers.values.toList()

    override fun addPeer(
        identifier: String,
        alias: String,
        fingerprintHex: String,
        isTrusted: Boolean,
        avatarEmoji: String,
        deviceName: String
    ) {
        storedPeers[identifier] = PeerBridgeModel(
            identifier = identifier,
            displayAlias = alias,
            fingerprintHex = fingerprintHex,
            isTrusted = isTrusted,
            isSaved = true,
            avatarEmoji = avatarEmoji,
            deviceName = deviceName
        )
    }

    override fun setPeerTrustStatus(peerIdentifier: String, isTrusted: Boolean) {
        val existing = storedPeers[peerIdentifier] ?: return
        storedPeers[peerIdentifier] = existing.copy(isTrusted = isTrusted)
    }

    override fun removePeer(identifier: String): Boolean = storedPeers.remove(identifier) != null

    override fun sendPackage(
        host: String,
        port: Int,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ) {
        sentTargetHost = host
        sentTargetPort = port
        onProgress(TransferProgressUpdate(TransferProgressPhase.Completed))
    }

    override fun cancelOutgoingTransfer() {
        cancelCallCount += 1
    }

    override fun downloadIncomingItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): List<RustDownloadedItem> {
        onProgress(TransferProgressUpdate(TransferProgressPhase.Completed))
        return itemIds.map { id ->
            RustDownloadedItem(itemId = id, savedFilePath = "/tmp/$id.bin", textContent = null)
        }
    }

    override fun finishIncomingPackage(packageId: String) = Unit

    override fun rejectIncomingPackage(packageId: String, reason: String) = Unit
}

private class FakeNsdPortAdvertiser : NsdPortAdvertising {
    val advertisedHistory = mutableListOf<Pair<LocalDeviceIdentity, Int>>()

    override fun startAdvertising(
        identity: LocalDeviceIdentity,
        listeningPort: Int,
        onRegistrationFailed: (reason: String, isRecoverable: Boolean) -> Unit
    ) {
        advertisedHistory.add(identity to listeningPort)
    }

    override fun stopAdvertising() = Unit

    override fun currentRegisteredServiceName(): String? = advertisedHistory.lastOrNull()?.first?.userNameId
}

private class FakeNsdPeerBrowser : NsdPeerBrowsing {
    private val _discoveredPeers = MutableStateFlow<List<DiscoveredLanPeer>>(emptyList())
    override val discoveredPeers: StateFlow<List<DiscoveredLanPeer>> = _discoveredPeers

    fun setDiscoveredPeers(peers: List<DiscoveredLanPeer>) {
        _discoveredPeers.value = peers
    }

    override fun startBrowsing(
        localPeerId: String,
        localServiceNameProvider: () -> String?,
        onDiscoveryFailed: (reason: String, isRecoverable: Boolean) -> Unit
    ) = Unit

    override fun refreshBrowsing() = Unit

    override fun stopBrowsing() {
        _discoveredPeers.value = emptyList()
    }

    override fun findPeerEndpoint(peerIdentifier: String): DiscoveredLanPeer? =
        _discoveredPeers.value.firstOrNull { it.peer.identifier == peerIdentifier }
}

private class FakeForegroundTransferGuard : ForegroundTransferGuarding {
    var beginCount = 0
    var endCount = 0

    override fun beginTransfer(statusText: UiText) {
        beginCount += 1
    }

    override fun endTransfer() {
        endCount += 1
    }
}

private class FakeReceivedFileExporter : ReceivedFileExporting {
    val exportedNames = mutableListOf<String>()

    override fun exportStagedFile(stagedFile: File, preferredName: String, mimeType: String): String {
        exportedNames.add(preferredName)
        return "Downloads/AirShip/$preferredName"
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class RustCoreBridgeTest {

    @Test
    fun testStartBroadcastingBindsRustPortThenAdvertisesAndReregistersOnAliasChange() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val fakeCore = FakeRustCoreController()
        val fakeAdvertiser = FakeNsdPortAdvertiser()
        val fakeBrowser = FakeNsdPeerBrowser()
        val fakeGuard = FakeForegroundTransferGuard()
        val fakeExporter = FakeReceivedFileExporter()

        val bridge = RustAirShipCoreBridge(
            rustCore = fakeCore,
            portAdvertiser = fakeAdvertiser,
            peerBrowser = fakeBrowser,
            fileExporter = fakeExporter,
            foregroundTransferGuard = fakeGuard,
            ioDispatcher = dispatcher
        )

        val startResult = bridge.startBroadcasting()
        assertTrue(startResult is BridgeResult.Success)
        assertEquals(1, fakeAdvertiser.advertisedHistory.size)
        assertEquals(54321, fakeAdvertiser.advertisedHistory[0].second)

        bridge.updateLocalDeviceAlias("Cris Pixel")
        assertEquals("Cris Pixel", bridge.getLocalDisplayAlias())
        assertEquals(2, fakeAdvertiser.advertisedHistory.size)
        assertEquals("Cris Pixel", fakeAdvertiser.advertisedHistory[1].first.displayAlias)
        assertEquals(54321, fakeAdvertiser.advertisedHistory[1].second)
    }

    @Test
    fun testSendAndReceiveWrapForegroundGuardAndExportFiles() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val fakeCore = FakeRustCoreController()
        val fakeAdvertiser = FakeNsdPortAdvertiser()
        val fakeBrowser = FakeNsdPeerBrowser()
        val fakeGuard = FakeForegroundTransferGuard()
        val fakeExporter = FakeReceivedFileExporter()

        val remotePeer = PeerBridgeModel(
            identifier = "USER_REMOTE1",
            displayAlias = "Felix iPhone",
            fingerprintHex = "c".repeat(64),
            isTrusted = false,
            isNearby = true
        )
        fakeBrowser.setDiscoveredPeers(listOf(DiscoveredLanPeer(remotePeer, "192.168.1.42", 53317)))

        val bridge = RustAirShipCoreBridge(
            rustCore = fakeCore,
            portAdvertiser = fakeAdvertiser,
            peerBrowser = fakeBrowser,
            fileExporter = fakeExporter,
            foregroundTransferGuard = fakeGuard,
            ioDispatcher = dispatcher
        )
        bridge.startBroadcasting()

        val sendResult = bridge.sendPackage(
            targetPeerId = "USER_REMOTE1",
            items = listOf(OutgoingAttachmentBridgeModel("i1", "note.txt", 5L, "text/plain", textContent = "hello"))
        )
        assertTrue(sendResult is BridgeResult.Success)
        assertEquals("192.168.1.42", fakeCore.sentTargetHost)
        assertEquals(53317, fakeCore.sentTargetPort)
        assertEquals(1, fakeGuard.beginCount)
        assertEquals(1, fakeGuard.endCount)

        fakeCore.incomingEventHandler?.invoke(
            IncomingPackageEvent.OfferReceived(
                IncomingPackageBridgeModel(
                    packageId = "pkg_1",
                    senderAlias = "Felix iPhone",
                    items = listOf(IncomingItemBridgeModel("item_1", "photo.jpg", 1024L, "image/jpeg"))
                )
            )
        )

        val receiveResult = bridge.acceptIncomingPackage("pkg_1", listOf("item_1"))
        assertTrue(receiveResult is BridgeResult.Success)
        val saved = (receiveResult as BridgeResult.Success).value
        assertEquals("Downloads/AirShip/photo.jpg", saved[0].savedFilePath)
        assertEquals(listOf("photo.jpg"), fakeExporter.exportedNames)
        assertEquals(2, fakeGuard.beginCount)
        assertEquals(2, fakeGuard.endCount)
    }

    @Test
    fun testMergeRustAndDiscoveredPeersCombinesTrustAndNearbyFlags() {
        val discovered = listOf(
            PeerBridgeModel("USER_1", "Alice iPhone", "a".repeat(64), isTrusted = false, isNearby = true)
        )
        val stored = listOf(
            PeerBridgeModel("USER_1", "Alice", "a".repeat(64), isTrusted = true, isSaved = true),
            PeerBridgeModel("USER_2", "Bob Mac", "b".repeat(64), isTrusted = false, isSaved = true)
        )

        val merged = mergeRustAndDiscoveredPeers(discovered, stored)
        assertEquals(2, merged.size)
        assertTrue(merged[0].isTrusted)
        assertTrue(merged[0].isNearby)
        assertTrue(merged[0].isSaved)
        assertEquals("USER_2", merged[1].identifier)
    }

    @Test
    fun testDiscoveredPeerSyncsUpdatedAliasEmojiAndPlaceholderFingerprintIntoStore() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val fakeCore = FakeRustCoreController()
        val fakeAdvertiser = FakeNsdPortAdvertiser()
        val fakeBrowser = FakeNsdPeerBrowser()
        val fakeGuard = FakeForegroundTransferGuard()
        val fakeExporter = FakeReceivedFileExporter()

        fakeCore.addPeer(
            identifier = "USER_IOS1",
            alias = "Old iPhone Name",
            fingerprintHex = "0".repeat(64),
            isTrusted = true,
            avatarEmoji = "😊"
        )
        val updatedFingerprint = "f".repeat(64)
        fakeBrowser.setDiscoveredPeers(
            listOf(
                DiscoveredLanPeer(
                    peer = PeerBridgeModel(
                        identifier = "USER_IOS1",
                        displayAlias = "Felix iPhone 16",
                        fingerprintHex = updatedFingerprint,
                        isTrusted = false,
                        isNearby = true,
                        avatarEmoji = "🦊"
                    ),
                    hostAddress = "192.168.1.50",
                    port = 53317
                )
            )
        )

        val bridge = RustAirShipCoreBridge(
            rustCore = fakeCore,
            portAdvertiser = fakeAdvertiser,
            peerBrowser = fakeBrowser,
            fileExporter = fakeExporter,
            foregroundTransferGuard = fakeGuard,
            ioDispatcher = dispatcher
        )

        val listed = (bridge.listPeers() as BridgeResult.Success).value
        assertEquals(1, listed.size)
        assertEquals("Felix iPhone 16", listed[0].displayAlias)
        assertEquals("🦊", listed[0].avatarEmoji)
        assertTrue(listed[0].isTrusted)
        assertEquals(updatedFingerprint, fakeCore.storedPeers["USER_IOS1"]?.fingerprintHex)
        assertEquals("🦊", fakeCore.storedPeers["USER_IOS1"]?.avatarEmoji)
    }

    @Test
    fun testResolveAndroidDeviceModelNameNormalizesManufacturerAndModel() {
        assertEquals("Google Pixel 9", resolveAndroidDeviceModelName("google", "Pixel 9"))
        assertEquals("OnePlus 12", resolveAndroidDeviceModelName("OnePlus", "OnePlus 12"))
        assertEquals("Pixel 8", resolveAndroidDeviceModelName("unknown", "Pixel 8"))
        assertEquals("Android Device", resolveAndroidDeviceModelName("Google", ""))
        assertTrue(isGenericFallbackDeviceName(""))
        assertTrue(isGenericFallbackDeviceName("Android Device"))
    }

    @Test
    fun testBridgeSeedsDefaultDeviceNameAndUpdatesOnDemand() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val fakeCore = FakeRustCoreController()
        val fakeAdvertiser = FakeNsdPortAdvertiser()
        val bridge = RustAirShipCoreBridge(
            rustCore = fakeCore,
            portAdvertiser = fakeAdvertiser,
            peerBrowser = FakeNsdPeerBrowser(),
            fileExporter = FakeReceivedFileExporter(),
            foregroundTransferGuard = FakeForegroundTransferGuard(),
            defaultDeviceName = "Google Pixel 9",
            ioDispatcher = dispatcher
        )

        assertEquals("Google Pixel 9", bridge.getLocalDeviceName())

        bridge.startBroadcasting()
        val updateResult = bridge.updateLocalDeviceName("  Cris's Pixel  ")
        assertTrue(updateResult is BridgeResult.Success)
        assertEquals("Cris's Pixel", bridge.getLocalDeviceName())
        assertEquals("Cris's Pixel", fakeAdvertiser.advertisedHistory.last().first.deviceName)
    }

    @Test
    fun testDiscoveredPeerSyncsDeviceNameIntoStore() = runTest {
        val dispatcher = UnconfinedTestDispatcher(testScheduler)
        val fakeCore = FakeRustCoreController()
        val fakeBrowser = FakeNsdPeerBrowser()
        val fingerprint = "e".repeat(64)

        fakeCore.addPeer(
            identifier = "USER_IOS2",
            alias = "Felix",
            fingerprintHex = fingerprint,
            isTrusted = true,
            avatarEmoji = "😊",
            deviceName = ""
        )
        fakeBrowser.setDiscoveredPeers(
            listOf(
                DiscoveredLanPeer(
                    peer = PeerBridgeModel(
                        identifier = "USER_IOS2",
                        displayAlias = "Felix",
                        fingerprintHex = fingerprint,
                        isTrusted = false,
                        isNearby = true,
                        avatarEmoji = "😊",
                        deviceName = "iPhone 16 Pro"
                    ),
                    hostAddress = "192.168.1.51",
                    port = 53317
                )
            )
        )

        val bridge = RustAirShipCoreBridge(
            rustCore = fakeCore,
            portAdvertiser = FakeNsdPortAdvertiser(),
            peerBrowser = fakeBrowser,
            fileExporter = FakeReceivedFileExporter(),
            foregroundTransferGuard = FakeForegroundTransferGuard(),
            defaultDeviceName = "Google Pixel 9",
            ioDispatcher = dispatcher
        )

        val listed = (bridge.listPeers() as BridgeResult.Success).value
        assertEquals("iPhone 16 Pro", listed[0].deviceName)
        assertEquals("iPhone 16 Pro", fakeCore.storedPeers["USER_IOS2"]?.deviceName)
    }

    @Test
    fun testTruncatedUtf8PrefixAndPeerDeviceFormatting() {
        val truncatedAscii = truncatedUtf8Prefix("a".repeat(80), maxBytes = 64)
        assertEquals(64, truncatedAscii.toByteArray(Charsets.UTF_8).size)

        val truncatedEmoji = truncatedUtf8Prefix("🚀".repeat(20), maxBytes = 10)
        assertEquals("🚀🚀", truncatedEmoji)
        assertEquals(8, truncatedEmoji.toByteArray(Charsets.UTF_8).size)

        val peerWithDevice = PeerBridgeModel(
            identifier = "USER_ABCD",
            displayAlias = "Felix",
            fingerprintHex = "a".repeat(64),
            isTrusted = false,
            deviceName = "iPhone 16"
        )
        assertEquals("iPhone 16", radarPeerDeviceLabel(peerWithDevice))
        assertEquals("iPhone 16 · USER_ABCD", formattedPeerSubtitle(peerWithDevice))

        val duplicateDevicePeer = peerWithDevice.copy(deviceName = "felix")
        assertEquals(null, radarPeerDeviceLabel(duplicateDevicePeer))

        val emptyDevicePeer = peerWithDevice.copy(deviceName = "")
        assertEquals("USER_ABCD", formattedPeerSubtitle(emptyDevicePeer))
    }
}

