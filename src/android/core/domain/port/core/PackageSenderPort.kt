package com.airship.domain.port.core

import com.airship.corebridge.OutgoingAttachmentBridgeModel
import com.airship.corebridge.TransferProgressUpdate
import com.airship.domain.model.DomainResult

interface PackageSenderPort {
    suspend fun sendPackage(
        targetPeerId: String,
        items: List<OutgoingAttachmentBridgeModel>,
        onProgress: (TransferProgressUpdate) -> Unit = {}
    ): DomainResult<Unit>

    suspend fun cancelOutgoingTransfer(): DomainResult<Unit>
}
