package com.airship.domain.port.userprofile

import com.airship.features.settings.UserAccountProfile

interface UserProfilePort {
    suspend fun fetchCurrentProfile(): UserAccountProfile
    suspend fun updateUsername(updatedUsername: String): UserAccountProfile
    suspend fun updateAvatarEmoji(updatedEmoji: String): UserAccountProfile
    suspend fun deleteAccount()
}
