package com.airship

import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageBridgeModel
import com.airship.corebridge.LocalDeviceIdentity
import com.airship.corebridge.MockCoreBridge
import com.airship.corebridge.PeerBridgeModel
import com.airship.corebridge.rustcore.RustAirShipCoreFacade
import com.airship.domain.model.DomainResult
import com.airship.domain.model.IncomingPackageDecision
import com.airship.domain.port.userprofile.UserProfilePort
import com.airship.domain.repository.SessionAwareUserProfileRepository
import com.airship.domain.usecase.DeleteAccountUseCase
import com.airship.domain.usecase.EvaluateIncomingPackageUseCase
import com.airship.domain.usecase.ResolveAndAddPeerUseCase
import com.airship.domain.usecase.SignOutUseCase
import com.airship.domain.usecase.UpdateUserProfileUseCase
import com.airship.features.auth.AuthService
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.auth.InMemoryDeviceRegistry
import com.airship.features.auth.RegisteredDeviceRecord
import com.airship.features.settings.UserAccountProfile
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private class InMemoryUserProfilePort(
    initial: UserAccountProfile = UserAccountProfile(username = "Guest", avatarEmoji = "🦊")
) : UserProfilePort {
    var profile: UserAccountProfile = initial
    var deleteCallCount: Int = 0

    override suspend fun fetchCurrentProfile(): UserAccountProfile = profile

    override suspend fun updateUsername(updatedUsername: String): UserAccountProfile {
        profile = profile.copy(username = updatedUsername)
        return profile
    }

    override suspend fun updateAvatarEmoji(updatedEmoji: String): UserAccountProfile {
        profile = profile.copy(avatarEmoji = updatedEmoji)
        return profile
    }

    override suspend fun deleteAccount() {
        deleteCallCount += 1
        profile = UserAccountProfile(username = "Guest", avatarEmoji = "🚀")
    }
}

class DomainUseCasesTest {

    @Test
    fun `evaluate incoming package requires manual approval when unauthenticated`() = runTest {
        val bridge = MockCoreBridge(
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "PEER_TRUSTED",
                    displayAlias = "Trusted",
                    fingerprintHex = "a".repeat(64),
                    isTrusted = true,
                    isSaved = true
                )
            )
        )
        val facade = RustAirShipCoreFacade(bridge)
        val auth = InMemoryAuthService()
        val useCase = EvaluateIncomingPackageUseCase(
            authSessionProvider = auth,
            peerDirectoryPort = facade
        )
        val offer = IncomingPackageBridgeModel(
            packageId = "pkg-1",
            senderIdentifier = "PEER_TRUSTED",
            senderAlias = "Trusted",
            senderFingerprintHex = "a".repeat(64),
            items = listOf(IncomingItemBridgeModel("1", "photo.jpg", 128, "image/jpeg"))
        )

        assertEquals(IncomingPackageDecision.RequireManualApproval, useCase.evaluate(offer))
    }

    @Test
    fun `evaluate incoming package auto-downloads when authenticated and sender is trusted`() = runTest {
        val bridge = MockCoreBridge(
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "PEER_TRUSTED",
                    displayAlias = "Trusted",
                    fingerprintHex = "a".repeat(64),
                    isTrusted = true,
                    isSaved = true
                )
            )
        )
        val facade = RustAirShipCoreFacade(bridge)
        val auth = InMemoryAuthService()
        auth.createAccount("cris@example.com", "StrongPass1!", "Cris")
        val useCase = EvaluateIncomingPackageUseCase(
            authSessionProvider = auth,
            peerDirectoryPort = facade
        )
        val offer = IncomingPackageBridgeModel(
            packageId = "pkg-1",
            senderIdentifier = "PEER_TRUSTED",
            senderAlias = "Trusted",
            senderFingerprintHex = "a".repeat(64),
            items = listOf(IncomingItemBridgeModel("1", "photo.jpg", 128, "image/jpeg"))
        )

        assertEquals(IncomingPackageDecision.AutoDownload, useCase.evaluate(offer))
    }

    @Test
    fun `resolve and add peer resolves metadata from directory and rejects own device`() = runTest {
        val bridge = MockCoreBridge(localUserNameId = "USER_SELF")
        val facade = RustAirShipCoreFacade(bridge)
        val registry = InMemoryDeviceRegistry()
        registry.registerDevice(
            uid = "uid-friend",
            record = RegisteredDeviceRecord(
                userNameId = "USER_FRIEND",
                displayAlias = "Friend",
                deviceName = "Pixel 9",
                avatarEmoji = "🦊",
                fingerprintHex = "b".repeat(64),
                publicKeyBase64 = "test-key",
                ownerUid = "uid-friend"
            )
        )
        val useCase = ResolveAndAddPeerUseCase(
            identityPort = facade,
            peerDirectoryPort = facade,
            peerDirectoryLookup = registry
        )

        val selfResult = useCase.execute(identifier = "USER_SELF", existingPeers = emptyList())
        assertTrue(selfResult is DomainResult.Failure)

        val friendResult = useCase.execute(identifier = "USER_FRIEND", existingPeers = emptyList())
        assertTrue(friendResult is DomainResult.Success)
        val resolved = (friendResult as DomainResult.Success).value
        assertTrue(resolved.wasDirectoryResolved)
        assertEquals("Friend", resolved.contactRecord.displayAlias)
        assertEquals("🦊", resolved.contactRecord.avatarEmoji)
    }

    @Test
    fun `sign out use case revokes cloud trust session and signs out auth`() = runTest {
        val bridge = MockCoreBridge(
            initialPeers = listOf(
                PeerBridgeModel(
                    identifier = "PEER_1",
                    displayAlias = "Peer 1",
                    fingerprintHex = "c".repeat(64),
                    isTrusted = true,
                    isSaved = true
                )
            )
        )
        val facade = RustAirShipCoreFacade(bridge)
        val auth = InMemoryAuthService()
        auth.createAccount("cris@example.com", "StrongPass1!", "Cris")
        var unregistered = false
        var revokedContacts = false
        val useCase = SignOutUseCase(
            peerDirectoryPort = facade,
            authService = auth,
            onUnregisterCurrentDevice = { unregistered = true },
            onRevokeLocalSavedPeers = { revokedContacts = true }
        )

        val result = useCase.execute()
        assertTrue(result is DomainResult.Success)
        assertTrue(unregistered)
        assertTrue(revokedContacts)
        assertFalse(auth.currentSession.isAuthenticated)
        val peers = (facade.listPeers() as DomainResult.Success).value
        assertFalse(peers.first().isTrusted)
    }

    @Test
    fun `update user profile use case updates store and reactive identity stream`() = runTest {
        val bridge = MockCoreBridge(localDisplayAlias = "OldName")
        val facade = RustAirShipCoreFacade(bridge)
        val profileStore = InMemoryUserProfilePort(UserAccountProfile(username = "OldName", avatarEmoji = "🚀"))
        var syncedDeviceCount = 0
        val useCase = UpdateUserProfileUseCase(
            profilePort = profileStore,
            identityPort = facade,
            onSyncCurrentDevice = { syncedDeviceCount += 1 }
        )

        val aliasResult = useCase.updateUsername("NewAlias")
        assertTrue(aliasResult is DomainResult.Success)
        assertEquals("NewAlias", facade.identityStream.value.displayAlias)
        assertEquals("NewAlias", profileStore.profile.username)

        val emojiResult = useCase.updateAvatarEmoji("🐱")
        assertTrue(emojiResult is DomainResult.Success)
        assertEquals("🐱", facade.identityStream.value.avatarEmoji)
        assertEquals(2, syncedDeviceCount)
    }

    @Test
    fun `session aware user profile repository routes between local and cloud stores`() = runTest {
        val auth = InMemoryAuthService()
        val local = InMemoryUserProfilePort(UserAccountProfile(username = "LocalOnly", avatarEmoji = "🚀"))
        val cloud = InMemoryUserProfilePort(UserAccountProfile(username = "CloudUser", avatarEmoji = "🦊"))
        val repo = SessionAwareUserProfileRepository(
            localStore = local,
            cloudStore = cloud,
            authSessionProvider = auth
        )

        assertEquals("LocalOnly", repo.fetchCurrentProfile().username)
        repo.updateUsername("LocalUpdated")
        assertEquals("LocalUpdated", local.profile.username)
        assertEquals("CloudUser", cloud.profile.username)

        auth.createAccount("cris@example.com", "StrongPass1!", "CloudUser")
        assertEquals("CloudUser", repo.fetchCurrentProfile().username)
        repo.updateUsername("CloudRenamed")
        assertEquals("CloudRenamed", cloud.profile.username)
        assertEquals("CloudRenamed", local.profile.username)
    }

    @Test
    fun `delete account use case cleans cloud data, deletes auth user, and resets identity`() = runTest {
        val bridge = MockCoreBridge(localFingerprint = "1234".repeat(16))
        val facade = RustAirShipCoreFacade(bridge)
        val auth = InMemoryAuthService()
        auth.createAccount("cris@example.com", "StrongPass1!", "Cris")
        val profileStore = InMemoryUserProfilePort(UserAccountProfile(username = "Cris", avatarEmoji = "🦊"))
        var deletedContacts = false
        var deletedDevices = false

        val useCase = DeleteAccountUseCase(
            identityPort = facade,
            peerDirectoryPort = facade,
            profilePort = profileStore,
            authService = auth,
            onDeleteAllAccountContacts = { deletedContacts = true },
            onDeleteAllAccountDevices = { deletedDevices = true }
        )

        val originalFingerprint = facade.currentIdentity().fingerprintHex
        val result = useCase.execute(reauthenticationPassword = "StrongPass1!")
        assertTrue(result is DomainResult.Success)
        assertTrue(deletedContacts)
        assertTrue(deletedDevices)
        assertEquals(1, profileStore.deleteCallCount)
        assertFalse(auth.currentSession.isAuthenticated)
        assertEquals(originalFingerprint.reversed(), facade.currentIdentity().fingerprintHex)
    }
}
