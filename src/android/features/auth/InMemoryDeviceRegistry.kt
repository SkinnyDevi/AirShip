package com.airship.features.auth

import com.airship.corebridge.resolvedPeerDeviceName

class InMemoryDeviceRegistry : DeviceRegistrySyncing, PeerDirectoryLookingUp {
    private val devicesByUid = mutableMapOf<String, MutableMap<String, RegisteredDeviceRecord>>()
    private val directoryByUserNameId = mutableMapOf<String, PeerDirectoryEntry>()

    override suspend fun registerDevice(
        uid: String,
        record: RegisteredDeviceRecord
    ): DeviceRegistryResult<Unit> {
        val normalized = record.copy(deviceName = resolvedPeerDeviceName(record.deviceName))
        val userDevices = devicesByUid.getOrPut(uid) { mutableMapOf() }
        userDevices[normalized.userNameId] = normalized
        directoryByUserNameId[normalized.userNameId] = PeerDirectoryEntry(
            ownerUid = uid,
            userNameId = normalized.userNameId,
            displayAlias = normalized.displayAlias,
            deviceName = normalized.deviceName,
            fingerprintHex = normalized.fingerprintHex
        )
        return DeviceRegistryResult.Success(Unit)
    }

    override suspend fun unregisterDevice(
        uid: String,
        userNameId: String
    ): DeviceRegistryResult<Unit> {
        devicesByUid[uid]?.remove(userNameId)
        val existingEntry = directoryByUserNameId[userNameId]
        if (existingEntry?.ownerUid == uid) {
            directoryByUserNameId.remove(userNameId)
        }
        return DeviceRegistryResult.Success(Unit)
    }

    override suspend fun listDevices(uid: String): DeviceRegistryResult<List<RegisteredDeviceRecord>> {
        val records = devicesByUid[uid]?.values?.toList().orEmpty()
        return DeviceRegistryResult.Success(records)
    }

    override suspend fun deleteAllDevicesForAccount(uid: String): DeviceRegistryResult<Unit> {
        val removed = devicesByUid.remove(uid)?.keys.orEmpty()
        removed.forEach { id ->
            if (directoryByUserNameId[id]?.ownerUid == uid) {
                directoryByUserNameId.remove(id)
            }
        }
        return DeviceRegistryResult.Success(Unit)
    }

    override suspend fun lookupPeer(userNameId: String): DeviceRegistryResult<PeerDirectoryEntry?> {
        val trimmed = userNameId.trim()
        return DeviceRegistryResult.Success(directoryByUserNameId[trimmed])
    }
}
