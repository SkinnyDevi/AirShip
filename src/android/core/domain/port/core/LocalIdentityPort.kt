package com.airship.domain.port.core

import com.airship.corebridge.LocalDeviceIdentity
import com.airship.domain.model.DomainResult
import kotlinx.coroutines.flow.StateFlow

interface LocalIdentityPort {
    val identityStream: StateFlow<LocalDeviceIdentity>

    fun currentIdentity(): LocalDeviceIdentity
    suspend fun updateAlias(updatedAlias: String): DomainResult<Unit>
    suspend fun updateAvatarEmoji(updatedEmoji: String): DomainResult<Unit>
    suspend fun updateDeviceName(updatedDeviceName: String): DomainResult<Unit>
    suspend fun resetIdentity(): DomainResult<String>
}
