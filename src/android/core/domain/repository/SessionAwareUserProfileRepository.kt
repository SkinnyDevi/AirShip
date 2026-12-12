package com.airship.domain.repository

import com.airship.domain.port.userprofile.UserProfilePort
import com.airship.features.auth.AuthSessionProvider
import com.airship.features.settings.UserAccountProfile

class SessionAwareUserProfileRepository(
    private val localStore: UserProfilePort,
    private val cloudStore: UserProfilePort,
    private val authSessionProvider: AuthSessionProvider
) : UserProfilePort {

    override suspend fun fetchCurrentProfile(): UserAccountProfile =
        activeStore().fetchCurrentProfile()

    override suspend fun updateUsername(updatedUsername: String): UserAccountProfile {
        if (!authSessionProvider.currentSession.isAuthenticated) {
            return localStore.updateUsername(updatedUsername)
        }
        val updated = cloudStore.updateUsername(updatedUsername)
        runCatching { localStore.updateUsername(updated.username) }
        return updated
    }

    override suspend fun updateAvatarEmoji(updatedEmoji: String): UserAccountProfile {
        if (!authSessionProvider.currentSession.isAuthenticated) {
            return localStore.updateAvatarEmoji(updatedEmoji)
        }
        val updated = cloudStore.updateAvatarEmoji(updatedEmoji)
        runCatching { localStore.updateAvatarEmoji(updated.avatarEmoji) }
        return updated
    }

    override suspend fun deleteAccount() {
        if (!authSessionProvider.currentSession.isAuthenticated) {
            localStore.deleteAccount()
            return
        }
        cloudStore.deleteAccount()
        localStore.deleteAccount()
    }

    private fun activeStore(): UserProfilePort =
        if (authSessionProvider.currentSession.isAuthenticated) cloudStore else localStore
}
