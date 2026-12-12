package com.airship

import com.airship.corebridge.BridgeResult
import com.airship.corebridge.CoreBridgeError
import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.NetworkInterfaceState
import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.corebridge.rustcore.RustAirShipCoreFacade
import com.airship.corebridge.toDomainError
import com.airship.corebridge.toDomainResult
import com.airship.domain.model.AirShipDomainError
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.core.NetworkTransportPort
import com.airship.domain.port.core.PackageReceiverPort
import com.airship.domain.port.core.PackageSenderPort
import com.airship.domain.port.core.PeerDirectoryPort
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private class FakeLocalIdentityPort(
    initial: LocalDeviceIdentity = LocalDeviceIdentity(
        userNameId = "USER_FAKE_1",
        displayAlias = "Fake Device",
        avatarEmoji = "🦊",
        deviceName = "Pixel 9",
        fingerprintHex = "a".repeat(64)
    )
) : LocalIdentityPort {
    private val _identityStream = MutableStateFlow(initial)
    override val identityStream: StateFlow<LocalDeviceIdentity> = _identityStream.asStateFlow()

    override fun currentIdentity(): LocalDeviceIdentity = _identityStream.value

    override suspend fun updateAlias(updatedAlias: String): DomainResult<Unit> {
        val trimmed = updatedAlias.trim()
        if (trimmed.isEmpty()) return DomainResult.Failure(AirShipDomainError.InvalidInput("Alias cannot be empty"))
        _identityStream.value = _identityStream.value.copy(displayAlias = trimmed, userNameId = trimmed)
        return DomainResult.Success(Unit)
    }

    override suspend fun updateAvatarEmoji(updatedEmoji: String): DomainResult<Unit> {
        _identityStream.value = _identityStream.value.copy(avatarEmoji = updatedEmoji)
        return DomainResult.Success(Unit)
    }

    override suspend fun updateDeviceName(updatedDeviceName: String): DomainResult<Unit> {
        _identityStream.value = _identityStream.value.copy(deviceName = updatedDeviceName.trim())
        return DomainResult.Success(Unit)
    }

    override suspend fun resetIdentity(): DomainResult<String> {
        val rotated = _identityStream.value.fingerprintHex.reversed()
        _identityStream.value = _identityStream.value.copy(fingerprintHex = rotated)
        return DomainResult.Success(rotated)
    }
}

private class FakePackageSenderPort : PackageSenderPort {
    var sentPeerIds: List<String> = emptyList()
    var cancelCount: Int = 0

    override suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit
    ): DomainResult<Unit> {
        if (items.isEmpty()) return DomainResult.Failure(AirShipDomainError.EmptyPayload)
        sentPeerIds = sentPeerIds + targetPeerId
        return DomainResult.Success(Unit)
    }

    override suspend fun cancelOutgoingTransfer(): DomainResult<Unit> {
        cancelCount += 1
        return DomainResult.Success(Unit)
    }
}

class CoreDomainPortsTest {

    @Test
    fun `narrow fake local identity port updates identity stream reactively`() = runTest {
        val port: LocalIdentityPort = FakeLocalIdentityPort()

        val aliasResult = port.updateAlias("CrisPhone")
        assertTrue(aliasResult is DomainResult.Success)
        assertEquals("CrisPhone", port.identityStream.value.displayAlias)

        val emojiResult = port.updateAvatarEmoji("🚀")
        assertTrue(emojiResult is DomainResult.Success)
        assertEquals("🚀", port.identityStream.value.avatarEmoji)

        val deviceNameResult = port.updateDeviceName("Pixel 9 Pro")
        assertTrue(deviceNameResult is DomainResult.Success)
        assertEquals("Pixel 9 Pro", port.identityStream.value.deviceName)
    }

    @Test
    fun `narrow fake package sender port rejects empty payload with domain error`() = runTest {
        val sender: PackageSenderPort = FakePackageSenderPort()
        val result = sender.sendPackage("PEER_1", emptyList())
        assertTrue(result is DomainResult.Failure)
        assertEquals(AirShipDomainError.EmptyPayload, (result as DomainResult.Failure).error)
    }

    @Test
    fun `mock core bridge conforms to all five segregated domain ports and emits identity stream updates`() = runTest {
        val bridge = MockCoreBridge(
            localUserNameId = "USER_ALPHA",
            localDisplayAlias = "Alpha",
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "PEER_1",
                    displayAlias = "Peer One",
                    fingerprintHex = "f".repeat(64),
                    isTrusted = true,
                    isSaved = true
                )
            )
        )

        val facade = RustAirShipCoreFacade(bridge)
        val identityPort: LocalIdentityPort = facade
        val networkPort: NetworkTransportPort = facade
        val peerPort: PeerDirectoryPort = facade
        val senderPort: PackageSenderPort = facade
        val receiverPort: PackageReceiverPort = facade

        assertEquals("Alpha", identityPort.identityStream.value.displayAlias)
        identityPort.updateAlias("Beta")
        assertEquals("Beta", identityPort.identityStream.value.displayAlias)
        identityPort.updateAvatarEmoji("🐧")
        assertEquals("🐧", identityPort.identityStream.value.avatarEmoji)
        identityPort.updateDeviceName("Pixel Fold")
        assertEquals("Pixel Fold", identityPort.identityStream.value.deviceName)

        assertTrue(networkPort.stop() is DomainResult.Success)
        assertEquals(NetworkInterfaceState.Stopped, networkPort.networkStateStream.value)
        assertTrue(networkPort.start() is DomainResult.Success)
        assertEquals(NetworkInterfaceState.Active, networkPort.networkStateStream.value)

        val peersBefore = (peerPort.listPeers() as DomainResult.Success).value
        assertEquals(1, peersBefore.size)
        assertTrue(peersBefore.first().isTrusted)
        assertTrue(peerPort.revokeCloudTrustSession() is DomainResult.Success)
        val peersAfter = (peerPort.listPeers() as DomainResult.Success).value
        assertFalse(peersAfter.first().isTrusted)

        assertTrue(senderPort.cancelOutgoingTransfer() is DomainResult.Success)
        assertTrue(receiverPort.finishPackage("pkg-1") is DomainResult.Success)
    }

    @Test
    fun `bridge errors map cleanly to domain errors and domain results`() {
        assertEquals(AirShipDomainError.EmptyPayload, CoreBridgeError.EmptyPayload().toDomainError())
        assertEquals(AirShipDomainError.TransferCancelled, CoreBridgeError.TransferCancelled().toDomainError())
        assertEquals(
            AirShipDomainError.PeerNotFound("PEER_X"),
            CoreBridgeError.PeerNotFound("PEER_X").toDomainError()
        )
        assertEquals(
            AirShipDomainError.ChecksumMismatch("photo.jpg"),
            CoreBridgeError.ChecksumMismatch("photo.jpg").toDomainError()
        )

        val failure: BridgeResult<Unit> = BridgeResult.Failure(
            message = "Local network unavailable: Wi-Fi off",
            error = CoreBridgeError.NetworkUnavailable("Wi-Fi off")
        )
        val domainResult = failure.toDomainResult()
        assertTrue(domainResult is DomainResult.Failure)
        assertEquals(
            AirShipDomainError.NetworkUnavailable("Wi-Fi off"),
            (domainResult as DomainResult.Failure).error
        )
    }
}
