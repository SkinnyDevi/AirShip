package com.airship.features.auth

import kotlinx.coroutines.flow.StateFlow

// -----------------------------------------------------------------------------
// Narrow Device Registry Ports (ISP / DIP)
// -----------------------------------------------------------------------------

interface DeviceRegistrySyncing {
    suspend fun registerDevice(uid: String, record: RegisteredDeviceRecord): DeviceRegistryResult<Unit>
    suspend fun unregisterDevice(uid: String, userNameId: String): DeviceRegistryResult<Unit>
    suspend fun listDevices(uid: String): DeviceRegistryResult<List<RegisteredDeviceRecord>>
    suspend fun deleteAllDevicesForAccount(uid: String): DeviceRegistryResult<Unit>
}

interface PeerDirectoryLookingUp {
    suspend fun lookupPeer(userNameId: String): DeviceRegistryResult<PeerDirectoryEntry?>
}

interface OwnAccountDeviceProviding {
    val ownAccountDeviceIds: StateFlow<Set<String>>
}
