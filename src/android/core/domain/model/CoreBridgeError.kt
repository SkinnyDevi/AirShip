package com.airship.corebridge

import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
import com.airship.domain.model.AirShipDomainError
import com.airship.domain.model.DomainResult
import com.skdvcsm.airship.R

sealed class CoreBridgeError(
    override val message: String,
    val uiText: UiText
) : Exception(message) {
    class EmptyPayload : CoreBridgeError(
        message = "Payload cannot be empty.",
        uiText = UiText.Resource(R.string.airship_payload_cannot_be_empty)
    )
    class InitializationFailed(reason: String) : CoreBridgeError(
        message = reason,
        uiText = localizeRawErrorText(reason)
    )
    class PeerNotFound(val peerIdentifier: String) : CoreBridgeError(
        message = "Peer '$peerIdentifier' is not reachable on Wi-Fi",
        uiText = UiText.Resource(R.string.airship_peer_str_is_not_reachable_on_wi_fi, peerIdentifier)
    )
    class TransferRejected(val reason: String) : CoreBridgeError(
        message = "Transfer rejected: $reason",
        uiText = UiText.Resource(R.string.airship_transfer_rejected_str, localizeRawErrorText(reason))
    )
    class NetworkUnavailable(reason: String) : CoreBridgeError(
        message = "Local network unavailable: $reason",
        uiText = UiText.Resource(R.string.airship_local_network_unavailable_str, localizeRawErrorText(reason))
    )
    class TransferFailed(reason: String) : CoreBridgeError(
        message = reason,
        uiText = localizeRawErrorText(reason)
    )
    class TransferCancelled : CoreBridgeError(
        message = "Transfer cancelled",
        uiText = UiText.Resource(R.string.airship_transfer_cancelled_2)
    )
    class ChecksumMismatch(val itemName: String) : CoreBridgeError(
        message = "Integrity check failed for $itemName",
        uiText = UiText.Resource(R.string.airship_integrity_check_failed_for_str, itemName)
    )
    class InvalidPayload(reason: String) : CoreBridgeError(
        message = "Invalid payload: $reason",
        uiText = UiText.Resource(R.string.airship_invalid_payload_str, localizeRawErrorText(reason))
    )
}

sealed class BridgeResult<out T> {
    data class Success<T>(val value: T) : BridgeResult<T>()
    data class Failure(
        val message: String,
        val error: CoreBridgeError? = null,
        val uiText: UiText = error?.uiText ?: localizeRawErrorText(message)
    ) : BridgeResult<Nothing>()
}

fun CoreBridgeError.toDomainError(): AirShipDomainError = when (this) {
    is CoreBridgeError.EmptyPayload -> AirShipDomainError.EmptyPayload
    is CoreBridgeError.InitializationFailed -> AirShipDomainError.InitializationFailed(message)
    is CoreBridgeError.PeerNotFound -> AirShipDomainError.PeerNotFound(peerIdentifier)
    is CoreBridgeError.TransferRejected -> AirShipDomainError.TransferRejected(reason)
    is CoreBridgeError.NetworkUnavailable -> AirShipDomainError.NetworkUnavailable(
        message.removePrefix("Local network unavailable: ")
    )
    is CoreBridgeError.TransferFailed -> AirShipDomainError.TransferFailed(message)
    is CoreBridgeError.TransferCancelled -> AirShipDomainError.TransferCancelled
    is CoreBridgeError.ChecksumMismatch -> AirShipDomainError.ChecksumMismatch(itemName)
    is CoreBridgeError.InvalidPayload -> AirShipDomainError.InvalidPayload(
        message.removePrefix("Invalid payload: ")
    )
}

fun <T> BridgeResult<T>.toDomainResult(): DomainResult<T> = when (this) {
    is BridgeResult.Success -> DomainResult.Success(value)
    is BridgeResult.Failure -> DomainResult.Failure(
        error?.toDomainError() ?: AirShipDomainError.Unknown(message)
    )
}

fun AirShipDomainError.toUiText(): UiText = when (this) {
    AirShipDomainError.EmptyPayload -> UiText.Resource(R.string.airship_payload_cannot_be_empty)
    is AirShipDomainError.InitializationFailed -> localizeRawErrorText(reason)
    is AirShipDomainError.PeerNotFound ->
        UiText.Resource(R.string.airship_peer_str_is_not_reachable_on_wi_fi, peerIdentifier)
    is AirShipDomainError.TransferRejected ->
        UiText.Resource(R.string.airship_transfer_rejected_str, localizeRawErrorText(reason))
    is AirShipDomainError.NetworkUnavailable ->
        UiText.Resource(R.string.airship_local_network_unavailable_str, localizeRawErrorText(reason))
    is AirShipDomainError.TransferFailed -> localizeRawErrorText(reason)
    AirShipDomainError.TransferCancelled -> UiText.Resource(R.string.airship_transfer_cancelled_2)
    is AirShipDomainError.ChecksumMismatch ->
        UiText.Resource(R.string.airship_integrity_check_failed_for_str, itemName)
    is AirShipDomainError.InvalidPayload ->
        UiText.Resource(R.string.airship_invalid_payload_str, localizeRawErrorText(reason))
    is AirShipDomainError.InvalidInput -> localizeRawErrorText(reason)
    AirShipDomainError.AuthenticationRequired -> localizeRawErrorText(description)
    is AirShipDomainError.StorageFailure -> localizeRawErrorText(reason)
    is AirShipDomainError.Unknown -> localizeRawErrorText(reason)
}
