package com.airship.firebase

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import com.airship.designsystem.UiText
import com.airship.domain.model.CloudNetworkUnavailableException
import com.airship.domain.model.CloudRequestDefaults
import com.airship.domain.model.withCloudRequestTimeout
import com.airship.features.auth.AuthError
import com.google.firebase.FirebaseNetworkException
import com.google.firebase.auth.FirebaseAuthException
import com.google.firebase.firestore.FirebaseFirestoreException
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException

fun interface CloudConnectivityChecking {
    fun isOnline(): Boolean
}

class AndroidConnectivityChecker(
    context: Context
) : CloudConnectivityChecking {
    private val appContext = context.applicationContext

    override fun isOnline(): Boolean {
        val connectivityManager = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return true
        val activeNetwork = connectivityManager.activeNetwork ?: return false
        val capabilities = connectivityManager.getNetworkCapabilities(activeNetwork) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }
}

internal fun isFirestoreNetworkErrorCodeName(codeName: String): Boolean =
    codeName == "UNAVAILABLE" || codeName == "DEADLINE_EXCEEDED"

internal fun isFirebaseAuthNetworkErrorCode(errorCode: String): Boolean =
    errorCode == "ERROR_NETWORK_REQUEST_FAILED"

internal fun isFirebaseNetworkError(error: Throwable): Boolean {
    var current: Throwable? = error
    val visited = HashSet<Throwable>()
    while (current != null && visited.add(current)) {
        when (current) {
            is CloudNetworkUnavailableException,
            is TimeoutCancellationException,
            is FirebaseNetworkException,
            is IOException -> return true
            is FirebaseFirestoreException -> {
                if (isFirestoreNetworkErrorCodeName(current.code.name)) {
                    return true
                }
            }
            is FirebaseAuthException -> {
                if (isFirebaseAuthNetworkErrorCode(current.errorCode)) {
                    return true
                }
            }
        }
        current = current.cause
    }
    return false
}

internal fun resolveFirebaseFailureMessage(
    error: Throwable,
    fallbackMessage: String,
    fallbackUiText: UiText
): Pair<String, UiText> {
    if (isFirebaseNetworkError(error)) {
        return "Network unavailable. Check your connection and try again." to AuthError.NetworkUnavailable.uiText
    }
    val detail = error.localizedMessage?.takeIf { it.isNotBlank() }
    return (detail ?: fallbackMessage) to (detail?.let(UiText::Plain) ?: fallbackUiText)
}

class FirebaseNetworkGuard(
    private val connectivityChecker: CloudConnectivityChecking = CloudConnectivityChecking { true },
    private val defaultTimeoutMs: Long = CloudRequestDefaults.RequestTimeoutMs
) {
    constructor(
        context: Context,
        defaultTimeoutMs: Long = CloudRequestDefaults.RequestTimeoutMs
    ) : this(
        connectivityChecker = AndroidConnectivityChecker(context),
        defaultTimeoutMs = defaultTimeoutMs
    )

    suspend fun <T> runRequest(
        timeoutMs: Long = defaultTimeoutMs,
        operation: suspend () -> T
    ): T {
        if (!connectivityChecker.isOnline()) {
            throw CloudNetworkUnavailableException()
        }
        return try {
            withCloudRequestTimeout(timeoutMs = timeoutMs, operation = operation)
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (error: Throwable) {
            if (isFirebaseNetworkError(error)) {
                throw CloudNetworkUnavailableException(cause = error)
            }
            throw error
        }
    }
}
