package com.airship.corebridge

sealed class CoreBridgeError(override val message: String) : Exception(message) {
    class InitializationFailed(reason: String) : CoreBridgeError(reason)
    class PeerNotFound(val peerIdentifier: String) :
        CoreBridgeError("Peer '$peerIdentifier' is not reachable on Wi-Fi")
    class TransferRejected(val reason: String) : CoreBridgeError("Transfer rejected: $reason")
    class NetworkUnavailable(reason: String) : CoreBridgeError("Local network unavailable: $reason")
    class TransferFailed(reason: String) : CoreBridgeError(reason)
    class TransferCancelled : CoreBridgeError("Transfer cancelled")
    class ChecksumMismatch(val itemName: String) :
        CoreBridgeError("Integrity check failed for $itemName")
    class InvalidPayload(reason: String) : CoreBridgeError("Invalid payload: $reason")
}

sealed class BridgeResult<out T> {
    data class Success<T>(val value: T) : BridgeResult<T>()
    data class Failure(
        val message: String,
        val error: CoreBridgeError? = null
    ) : BridgeResult<Nothing>()
}
