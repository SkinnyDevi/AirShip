package com.airship.features.auth

interface EmailDomainValidating {
    suspend fun ensureDomainCanReceiveEmail(normalizedEmail: String): AuthResult<Unit>
}
