package com.airship.features.auth

interface DeviceRegistrySyncing {
    suspend fun registerDevice(uid: String, record: RegisteredDeviceRecord): DeviceRegistryResult<Unit>
    suspend fun unregisterDevice(uid: String, userNameId: String): DeviceRegistryResult<Unit>
    suspend fun listDevices(uid: String): DeviceRegistryResult<List<RegisteredDeviceRecord>>
    suspend fun deleteAllDevicesForAccount(uid: String): DeviceRegistryResult<Unit>
}
