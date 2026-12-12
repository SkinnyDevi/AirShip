package com.airship.domain.usecase

import com.airship.domain.model.AirShipDomainError
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.PeerDirectoryPort
import com.airship.features.auth.AuthResult
import com.airship.features.auth.AuthService

class SignOutUseCase(
    private val peerDirectoryPort: PeerDirectoryPort,
    private val authService: AuthService,
    private val onUnregisterCurrentDevice: suspend () -> Unit = {},
    private val onRevokeLocalSavedPeers: suspend () -> Unit = {}
) {
    suspend fun execute(): DomainResult<Unit> {
        onUnregisterCurrentDevice()
        val revokeResult = peerDirectoryPort.revokeCloudTrustSession()
        if (revokeResult is DomainResult.Failure) return revokeResult
        onRevokeLocalSavedPeers()
        return when (val signOutResult = authService.signOut()) {
            is AuthResult.Success -> DomainResult.Success(Unit)
            is AuthResult.Failure -> DomainResult.Failure(AirShipDomainError.Unknown(signOutResult.error.toString()))
        }
    }
}
