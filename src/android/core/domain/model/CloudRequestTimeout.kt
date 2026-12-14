package com.airship.domain.model

import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout

object CloudRequestDefaults {
    const val RequestTimeoutMs: Long = 8_000L
}

class CloudNetworkUnavailableException(
    message: String = "Network unavailable. Check your connection and try again.",
    cause: Throwable? = null
) : Exception(message, cause)

suspend fun <T> withCloudRequestTimeout(
    timeoutMs: Long = CloudRequestDefaults.RequestTimeoutMs,
    timeoutError: () -> Throwable = { CloudNetworkUnavailableException() },
    operation: suspend () -> T
): T {
    return try {
        withTimeout(timeoutMs) {
            operation()
        }
    } catch (_: TimeoutCancellationException) {
        throw timeoutError()
    }
}
