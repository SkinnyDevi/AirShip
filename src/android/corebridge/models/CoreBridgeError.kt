package com.airship.corebridge

import com.airship.designsystem.AirShipLocalization

sealed class CoreBridgeError(override val message: String) : Exception(message) {
    class EmptyPayload : CoreBridgeError(AirShipLocalization.string("Payload cannot be empty."))
    class InitializationFailed(reason: String) :
        CoreBridgeError(AirShipLocalization.localizeErrorMessage(reason))
    class PeerNotFound(val peerIdentifier: String) :
        CoreBridgeError(AirShipLocalization.format("Peer '%s' is not reachable on Wi-Fi", peerIdentifier))
    class TransferRejected(val reason: String) :
        CoreBridgeError(AirShipLocalization.format("Transfer rejected: %s", AirShipLocalization.localizeErrorMessage(reason)))
    class NetworkUnavailable(reason: String) :
        CoreBridgeError(AirShipLocalization.format("Local network unavailable: %s", AirShipLocalization.localizeErrorMessage(reason)))
    class TransferFailed(reason: String) :
        CoreBridgeError(AirShipLocalization.localizeErrorMessage(reason))
    class TransferCancelled : CoreBridgeError(AirShipLocalization.string("Transfer cancelled"))
    class ChecksumMismatch(val itemName: String) :
        CoreBridgeError(AirShipLocalization.format("Integrity check failed for %s", itemName))
    class InvalidPayload(reason: String) :
        CoreBridgeError(AirShipLocalization.format("Invalid payload: %s", AirShipLocalization.localizeErrorMessage(reason)))
}

sealed class BridgeResult<out T> {
    data class Success<T>(val value: T) : BridgeResult<T>()
    data class Failure(
        val message: String,
        val error: CoreBridgeError? = null
    ) : BridgeResult<Nothing>()
}
