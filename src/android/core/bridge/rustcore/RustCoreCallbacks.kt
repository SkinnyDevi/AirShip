package com.airship.corebridge.rustcore

import com.airship.corebridge.IncomingPackageEvent
import com.airship.corebridge.TransferProgressUpdate
import uniffi.airship_ffi.FfiIncomingEventCallback
import uniffi.airship_ffi.FfiIncomingPackageEvent
import uniffi.airship_ffi.FfiTransferProgressCallback
import uniffi.airship_ffi.FfiTransferProgressPhase

internal class RustTransferProgressCallbackBridge(
    private val onProgressHandler: (TransferProgressUpdate) -> Unit
) : FfiTransferProgressCallback {
    override fun onProgress(phase: FfiTransferProgressPhase) {
        onProgressHandler(mapFfiProgressPhase(phase))
    }
}

internal class RustIncomingEventCallbackBridge(
    private val onEventHandler: (IncomingPackageEvent) -> Unit
) : FfiIncomingEventCallback {
    override fun onEvent(event: FfiIncomingPackageEvent) {
        onEventHandler(mapFfiIncomingEvent(event))
    }
}

