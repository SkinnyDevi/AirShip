package com.airship.corebridge

sealed class TransferProgressPhase {
    data object Connecting : TransferProgressPhase()
    data object AwaitingApproval : TransferProgressPhase()
    data class Transferring(val completedBytes: Long, val totalBytes: Long) : TransferProgressPhase()
    data object Completed : TransferProgressPhase()
    data class Failed(val message: String) : TransferProgressPhase()
}

data class TransferProgressUpdate(
    val phase: TransferProgressPhase
) {
    val fractionCompleted: Float
        get() = when (val current = phase) {
            is TransferProgressPhase.Transferring -> {
                if (current.totalBytes <= 0L) 0f
                else (current.completedBytes.toFloat() / current.totalBytes.toFloat()).coerceIn(0f, 1f)
            }
            TransferProgressPhase.Completed -> 1f
            else -> 0f
        }
}
