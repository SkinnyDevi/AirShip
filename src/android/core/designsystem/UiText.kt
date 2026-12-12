package com.airship.designsystem

import android.content.Context
import androidx.annotation.PluralsRes
import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import com.skdvcsm.airship.R
import java.util.Locale

sealed interface UiText {
    data class Resource(
        @param:StringRes val resId: Int,
        val args: List<Any> = emptyList()
    ) : UiText {
        constructor(@StringRes resId: Int, vararg args: Any) : this(resId, args.toList())
    }

    data class Plural(
        @param:PluralsRes val resId: Int,
        val quantity: Int,
        val args: List<Any> = listOf(quantity)
    ) : UiText {
        constructor(@PluralsRes resId: Int, quantity: Int, vararg args: Any) : this(
            resId,
            quantity,
            if (args.isEmpty()) listOf(quantity) else args.toList()
        )
    }

    data class Plain(val value: String) : UiText

    @Composable
    fun asString(): String = when (this) {
        is Resource -> {
            if (args.isEmpty()) {
                stringResource(resId)
            } else {
                val resolvedArgs = args.map { if (it is UiText) it.asString() else it }
                stringResource(resId, *resolvedArgs.toTypedArray())
            }
        }
        is Plural -> {
            val resolvedArgs = args.map { if (it is UiText) it.asString() else it }
            pluralStringResource(resId, quantity, *resolvedArgs.toTypedArray())
        }
        is Plain -> value
    }

    fun asString(context: Context): String = when (this) {
        is Resource -> {
            if (args.isEmpty()) {
                context.getString(resId)
            } else {
                val resolvedArgs = args.map { if (it is UiText) it.asString(context) else it }
                context.getString(resId, *resolvedArgs.toTypedArray())
            }
        }
        is Plural -> {
            val resolvedArgs = args.map { if (it is UiText) it.asString(context) else it }
            context.resources.getQuantityString(resId, quantity, *resolvedArgs.toTypedArray())
        }
        is Plain -> value
    }
}

fun localizeRawErrorText(rawMessage: String): UiText {
    if (rawMessage.isBlank()) return UiText.Plain(rawMessage)

    val prefixFormats = listOf(
        "Transfer rejected: " to R.string.airship_transfer_rejected_str,
        "Transfer failed: " to R.string.airship_transfer_failed_str,
        "Local network unavailable: " to R.string.airship_local_network_unavailable_str,
        "Invalid payload: " to R.string.airship_invalid_payload_str,
        "Network Error: " to R.string.airship_network_error_str
    )
    for ((prefix, resId) in prefixFormats) {
        if (rawMessage.startsWith(prefix)) {
            val detail = rawMessage.removePrefix(prefix)
            return UiText.Resource(resId, localizeRawErrorText(detail))
        }
    }
    if (rawMessage.startsWith("Peer not found: ")) {
        return UiText.Resource(R.string.airship_peer_not_found_str, rawMessage.removePrefix("Peer not found: "))
    }

    val lower = rawMessage.lowercase(Locale.ROOT)
    return when {
        "broken pipe" in lower ||
            "connection reset" in lower ||
            "socket closed" in lower ||
            "connection abort" in lower ||
            "unexpected end of stream" in lower ->
            UiText.Resource(R.string.airship_connection_lost_with_peer_please_try_again)

        "connection refused" in lower ||
            "no route to host" in lower ||
            "network is unreachable" in lower ->
            UiText.Resource(R.string.airship_unable_to_connect_to_peer_on_wi_fi)

        "timed out" in lower || "timeout" in lower ->
            UiText.Resource(R.string.airship_connection_timed_out)

        rawMessage == "Declined by user" ->
            UiText.Resource(R.string.airship_declined_by_user)

        rawMessage == "Transfer cancelled by sender" ->
            UiText.Resource(R.string.airship_transfer_cancelled_by_sender)

        rawMessage == "The transfer was cancelled by the sender." ->
            UiText.Resource(R.string.airship_the_transfer_was_cancelled_by_the_sender)

        rawMessage == "Transfer rejected by recipient" ->
            UiText.Resource(R.string.airship_transfer_rejected_by_recipient)

        rawMessage == "Transfer error reported by recipient" ->
            UiText.Resource(R.string.airship_transfer_error_reported_by_recipient)

        rawMessage == "Incoming transfer session expired" ->
            UiText.Resource(R.string.airship_incoming_transfer_session_expired)

        else -> UiText.Plain(rawMessage)
    }
}
