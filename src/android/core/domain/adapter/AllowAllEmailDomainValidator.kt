package com.airship.features.auth

class AllowAllEmailDomainValidator : EmailDomainValidating {
    override suspend fun ensureDomainCanReceiveEmail(normalizedEmail: String): AuthResult<Unit> =
        AuthResult.Success(Unit)
}
