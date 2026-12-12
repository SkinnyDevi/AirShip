package com.airship.domain.model

import com.airship.features.auth.TrustedContactRecord

data class ResolvedPeerAdditionResult(
    val contactRecord: TrustedContactRecord,
    val wasDirectoryResolved: Boolean
)
