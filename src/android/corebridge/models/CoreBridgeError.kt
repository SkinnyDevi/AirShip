package com.airship.corebridge

import com.airship.designsystem.UiText
import com.airship.designsystem.localizeRawErrorText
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
