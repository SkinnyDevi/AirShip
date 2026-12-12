package com.airship.domain.usecase

import com.airship.domain.model.AirShipDomainError
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.core.PeerDirectoryPort
import com.airship.domain.port.userprofile.UserProfilePort
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthService
import com.airship.features.settings.UserAccountProfile

class DeleteAccountUseCase(
    private val identityPort: LocalIdentityPort,
    private val peerDirectoryPort: PeerDirectoryPort,
    private val profilePort: UserProfilePort,
    private val authService: AuthService? = null,
    private val onDeleteAllAccountContacts: suspend () -> Unit = {},
    private val onDeleteAllAccountDevices: suspend () -> Unit = {}
) {
    suspend fun execute(reauthenticationPassword: String): DomainResult<UserAccountProfile> {
        if (authService != null && authService.currentSession.isAuthenticated) {
            return executeCloudDeletion(authService, reauthenticationPassword)
        }
        return executeLocalDeletion()
    }

    private suspend fun executeCloudDeletion(
        authService: AuthService,
        password: String
    ): DomainResult<UserAccountProfile> {
        if (password.isEmpty()) {
            return DomainResult.Failure(AirShipDomainError.InvalidInput("Password cannot be empty."))
        }
        val deleteResult = authService.deleteAccount(
            currentPassword = password,
            onBeforeDelete = {
                onDeleteAllAccountContacts()
                onDeleteAllAccountDevices()
                peerDirectoryPort.revokeCloudTrustSession()
                profilePort.deleteAccount()
            }
        )
        if (deleteResult is AuthResult.Failure) {
            return DomainResult.Failure(AirShipDomainError.Unknown(deleteResult.error.toString()))
        }
        val resetResult = identityPort.resetIdentity()
        if (resetResult is DomainResult.Failure) return resetResult
        return DomainResult.Success(profilePort.fetchCurrentProfile())
    }

    private suspend fun executeLocalDeletion(): DomainResult<UserAccountProfile> {
        profilePort.deleteAccount()
        val resetResult = identityPort.resetIdentity()
        if (resetResult is DomainResult.Failure) return resetResult
        return DomainResult.Success(profilePort.fetchCurrentProfile())
    }
}
