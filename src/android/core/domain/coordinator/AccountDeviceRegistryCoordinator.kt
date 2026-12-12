package com.airship.features.auth

import android.util.Base64
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.resolvedPeerAvatarEmoji
import com.airship.corebridge.resolvedPeerDeviceName
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

private fun encodePublicKeyBase64(bytes: ByteArray): String {
    if (bytes.isEmpty()) return ""
    return runCatching { Base64.encodeToString(bytes, Base64.NO_WRAP) }
        .getOrElse { java.util.Base64.getEncoder().encodeToString(bytes) }
}

class AccountDeviceRegistryCoordinator(
    private val coreBridge: AirShipCoreBridge,
    private val registry: DeviceRegistrySyncing,
    private val platform: String = "android"
) : OwnAccountDeviceProviding {

    private val _ownAccountDeviceIds = MutableStateFlow<Set<String>>(emptySet())
    override val ownAccountDeviceIds: StateFlow<Set<String>> = _ownAccountDeviceIds.asStateFlow()

    suspend fun syncCurrentDeviceForAccount(uid: String): DeviceRegistryResult<Unit> {
        val record = buildCurrentDeviceRecord(uid)
        val registerResult = registry.registerDevice(uid, record)
        if (registerResult is DeviceRegistryResult.Failure) return registerResult
        refreshOwnAccountDeviceIds(uid)
        return DeviceRegistryResult.Success(Unit)
    }

    suspend fun unregisterCurrentDevice(uid: String): DeviceRegistryResult<Unit> {
        val localId = coreBridge.getLocalUserNameId()
        val result = registry.unregisterDevice(uid, localId)
        _ownAccountDeviceIds.value = emptySet()
        return result
    }

    suspend fun deleteAllDevicesForAccount(uid: String): DeviceRegistryResult<Unit> {
        val result = registry.deleteAllDevicesForAccount(uid)
        _ownAccountDeviceIds.value = emptySet()
        return result
    }

    suspend fun refreshOwnAccountDeviceIds(uid: String) {
        val result = registry.listDevices(uid)
        if (result is DeviceRegistryResult.Success) {
            val localId = coreBridge.getLocalUserNameId()
            _ownAccountDeviceIds.value = result.value
                .map { it.userNameId }
                .filter { it != localId }
                .toSet()
        }
    }

    fun clearLocalDeviceCache() {
        _ownAccountDeviceIds.value = emptySet()
    }

    private fun buildCurrentDeviceRecord(uid: String): RegisteredDeviceRecord =
        RegisteredDeviceRecord(
            userNameId = coreBridge.getLocalUserNameId(),
            deviceName = resolvedPeerDeviceName(coreBridge.getLocalDeviceName()),
            displayAlias = coreBridge.getLocalDisplayAlias(),
            avatarEmoji = resolvedPeerAvatarEmoji(coreBridge.getLocalAvatarEmoji()),
            fingerprintHex = coreBridge.getLocalFingerprint(),
            publicKeyBase64 = encodePublicKeyBase64(coreBridge.getLocalPublicKeyBytes()),
            platform = platform,
            ownerUid = uid
        )
}
