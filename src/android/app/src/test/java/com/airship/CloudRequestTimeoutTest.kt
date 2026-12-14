package com.airship

import com.airship.designsystem.UiText
import com.airship.domain.model.CloudNetworkUnavailableException
import com.airship.domain.model.CloudRequestDefaults
import com.airship.domain.model.withCloudRequestTimeout
import com.airship.features.auth.AuthError
import com.airship.firebase.CloudConnectivityChecking
import com.airship.firebase.FirebaseNetworkGuard
import com.airship.firebase.isFirebaseAuthNetworkErrorCode
import com.airship.firebase.isFirebaseNetworkError
import com.airship.firebase.isFirestoreNetworkErrorCodeName
import com.airship.firebase.resolveFirebaseFailureMessage
import java.io.IOException
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CloudRequestTimeoutTest {

    @Test
    fun testDefaultRequestTimeoutMatchesSpec() {
        assertEquals(8_000L, CloudRequestDefaults.RequestTimeoutMs)
    }

    @Test
    fun testWithCloudRequestTimeoutReturnsResultBeforeDeadline() = runTest {
        val value = withCloudRequestTimeout(timeoutMs = 1_000L) {
            delay(50L)
            "ok"
        }
        assertEquals("ok", value)
    }

    @Test
    fun testWithCloudRequestTimeoutThrowsNetworkUnavailableWhenExceeded() = runTest {
        var caught: Throwable? = null
        try {
            withCloudRequestTimeout(timeoutMs = 100L) {
                delay(5_000L)
                "never"
            }
        } catch (error: Throwable) {
            caught = error
        }
        assertTrue(caught is CloudNetworkUnavailableException)
    }

    @Test
    fun testWithCloudRequestTimeoutPropagatesOperationFailure() = runTest {
        val expected = IllegalStateException("validation failed")
        var caught: Throwable? = null
        try {
            withCloudRequestTimeout(timeoutMs = 1_000L) {
                throw expected
            }
        } catch (error: Throwable) {
            caught = error
        }
        assertTrue(caught is IllegalStateException)
        assertEquals("validation failed", caught?.message)
    }

    @Test
    fun testFirebaseNetworkGuardFailsFastWhenOffline() = runTest {
        var operationInvoked = false
        val guard = FirebaseNetworkGuard(
            connectivityChecker = CloudConnectivityChecking { false },
            defaultTimeoutMs = 1_000L
        )
        var caught: Throwable? = null
        try {
            guard.runRequest {
                operationInvoked = true
                "ok"
            }
        } catch (error: Throwable) {
            caught = error
        }
        assertFalse(operationInvoked)
        assertTrue(caught is CloudNetworkUnavailableException)
    }

    @Test
    fun testFirebaseNetworkGuardMapsNetworkErrorsAndPreservesOtherErrors() = runTest {
        val guard = FirebaseNetworkGuard(
            connectivityChecker = CloudConnectivityChecking { true },
            defaultTimeoutMs = 1_000L
        )

        var ioCaught: Throwable? = null
        try {
            guard.runRequest { throw IOException("socket closed") }
        } catch (error: Throwable) {
            ioCaught = error
        }
        assertTrue(ioCaught is CloudNetworkUnavailableException)

        assertTrue(isFirestoreNetworkErrorCodeName("UNAVAILABLE"))
        assertTrue(isFirestoreNetworkErrorCodeName("DEADLINE_EXCEEDED"))
        assertFalse(isFirestoreNetworkErrorCodeName("PERMISSION_DENIED"))

        assertTrue(isFirebaseAuthNetworkErrorCode("ERROR_NETWORK_REQUEST_FAILED"))
        assertFalse(isFirebaseAuthNetworkErrorCode("ERROR_WRONG_PASSWORD"))

        val wrappedIo = RuntimeException("wrapper", IOException("unreachable"))
        assertTrue(isFirebaseNetworkError(wrappedIo))

        val (_, networkUiText) = resolveFirebaseFailureMessage(
            error = wrappedIo,
            fallbackMessage = "fallback",
            fallbackUiText = UiText.Plain("fallback")
        )
        assertEquals(AuthError.NetworkUnavailable.uiText, networkUiText)

        val (otherMessage, otherUiText) = resolveFirebaseFailureMessage(
            error = IllegalStateException("custom error"),
            fallbackMessage = "fallback",
            fallbackUiText = UiText.Plain("fallback")
        )
        assertEquals("custom error", otherMessage)
        assertEquals(UiText.Plain("custom error"), otherUiText)
    }
}
