package com.airship.domain.lifecycle

import com.airship.domain.model.AppLifecyclePhase
import com.airship.domain.port.core.NetworkTransportPort
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

class AppLifecycleCoordinator(
    private val networkTransport: NetworkTransportPort,
    private val onForegroundSessionCheck: suspend () -> Unit = {}
) {
    private val mutex = Mutex()
    private var hasStartedOnce = false
    private var wasStoppedInBackground = false

    suspend fun handlePhaseChange(phase: AppLifecyclePhase) = mutex.withLock {
        when (phase) {
            AppLifecyclePhase.Foreground -> handleForeground()
            AppLifecyclePhase.Background -> handleBackground()
            AppLifecyclePhase.Inactive -> Unit
        }
    }

    private suspend fun handleForeground() {
        onForegroundSessionCheck()
        if (!hasStartedOnce || wasStoppedInBackground) {
            hasStartedOnce = true
            wasStoppedInBackground = false
            networkTransport.start()
            return
        }
        networkTransport.handleAppForegrounded()
    }

    private suspend fun handleBackground() {
        wasStoppedInBackground = true
        networkTransport.stop()
    }
}
