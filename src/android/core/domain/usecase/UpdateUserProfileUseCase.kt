package com.airship.domain.usecase

import com.airship.domain.model.AirShipDomainError
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.userprofile.UserProfilePort
import com.airship.features.settings.UserAccountProfile

class UpdateUserProfileUseCase(
    private val profilePort: UserProfilePort,
    private val identityPort: LocalIdentityPort,
    private val onSyncCurrentDevice: suspend () -> Unit = {}
) {
    suspend fun loadAndSyncProfile(): DomainResult<UserAccountProfile> {
        val loadedProfile = profilePort.fetchCurrentProfile()
        if (loadedProfile.avatarEmoji != identityPort.currentIdentity().avatarEmoji) {
            identityPort.updateAvatarEmoji(loadedProfile.avatarEmoji)
        }
        return DomainResult.Success(loadedProfile)
    }

    suspend fun updateUsername(rawUsername: String): DomainResult<UserAccountProfile> {
        val trimmed = rawUsername.trim()
        if (trimmed.isEmpty()) {
            return DomainResult.Failure(AirShipDomainError.InvalidInput("Username cannot be empty."))
        }
        val updatedProfile = profilePort.updateUsername(trimmed)
        val identityResult = identityPort.updateAlias(updatedProfile.username)
        if (identityResult is DomainResult.Failure) return identityResult
        onSyncCurrentDevice()
        return DomainResult.Success(updatedProfile)
    }

    suspend fun updateAvatarEmoji(rawEmoji: String): DomainResult<UserAccountProfile> {
        val trimmed = rawEmoji.trim()
        if (trimmed.isEmpty()) {
            return DomainResult.Failure(AirShipDomainError.InvalidInput("Avatar emoji cannot be empty."))
        }
        val updatedProfile = profilePort.updateAvatarEmoji(trimmed)
        val identityResult = identityPort.updateAvatarEmoji(updatedProfile.avatarEmoji)
        if (identityResult is DomainResult.Failure) return identityResult
        onSyncCurrentDevice()
        return DomainResult.Success(updatedProfile)
    }

    suspend fun updateDeviceName(rawDeviceName: String): DomainResult<String> {
        val trimmed = rawDeviceName.trim()
        if (trimmed.isEmpty()) {
            return DomainResult.Failure(AirShipDomainError.InvalidInput("Device name cannot be empty."))
        }
        val identityResult = identityPort.updateDeviceName(trimmed)
        if (identityResult is DomainResult.Failure) return identityResult
        onSyncCurrentDevice()
        return DomainResult.Success(identityPort.currentIdentity().deviceName)
    }
}
