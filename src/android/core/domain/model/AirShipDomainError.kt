package com.airship.domain.model

sealed class AirShipDomainError(val description: String) {
    data object EmptyPayload : AirShipDomainError("Payload cannot be empty.")
    data class InitializationFailed(val reason: String) : AirShipDomainError("Failed to initialize shared core: $reason")
    data class PeerNotFound(val peerIdentifier: String) : AirShipDomainError("Peer '$peerIdentifier' is not reachable on Wi-Fi")
    data class TransferRejected(val reason: String) : AirShipDomainError("Transfer rejected: $reason")
    data class NetworkUnavailable(val reason: String) : AirShipDomainError("Local network unavailable: $reason")
    data class TransferFailed(val reason: String) : AirShipDomainError(reason)
    data object TransferCancelled : AirShipDomainError("Transfer cancelled")
    data class ChecksumMismatch(val itemName: String) : AirShipDomainError("Integrity check failed for $itemName")
    data class InvalidPayload(val reason: String) : AirShipDomainError("Invalid payload: $reason")
    data class InvalidInput(val reason: String) : AirShipDomainError(reason)
    data object AuthenticationRequired : AirShipDomainError("Sign in to manage trusted peers and automatic downloads.")
    data class StorageFailure(val reason: String) : AirShipDomainError("Storage error: $reason")
    data class Unknown(val reason: String) : AirShipDomainError(reason)
}

sealed class DomainResult<out T> {
    data class Success<T>(val value: T) : DomainResult<T>()
    data class Failure(val error: AirShipDomainError) : DomainResult<Nothing>()

    val isSuccess: Boolean
        get() = this is Success

    val isFailure: Boolean
        get() = this is Failure

    fun getOrNull(): T? = (this as? Success)?.value

    fun errorOrNull(): AirShipDomainError? = (this as? Failure)?.error
}
