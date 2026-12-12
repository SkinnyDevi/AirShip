package com.airship.features.auth

interface PeerDirectoryLookingUp {
    suspend fun lookupPeer(userNameId: String): DeviceRegistryResult<PeerDirectoryEntry?>
}
