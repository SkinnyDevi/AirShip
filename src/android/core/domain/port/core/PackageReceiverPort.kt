package com.airship.domain.port.core

import com.airship.corebridge.IncomingItemBridgeModel
import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.TransferProgressUpdate
import com.airship.domain.model.DomainResult
import kotlinx.coroutines.flow.Flow

interface PackageReceiverPort {
    val incomingPackageEvents: Flow<IncomingPackageEvent>

    suspend fun downloadItems(
        packageId: String,
        itemIds: List<String>,
        onProgress: (TransferProgressUpdate) -> Unit = {}
    ): DomainResult<List<IncomingItemBridgeModel>>

    suspend fun finishPackage(packageId: String): DomainResult<Unit>
    suspend fun rejectPackage(packageId: String, reason: String): DomainResult<Unit>
}
