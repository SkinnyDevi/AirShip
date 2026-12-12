package com.airship.features.auth

import kotlinx.coroutines.flow.StateFlow

interface AuthSessionProvider {
    val sessionFlow: StateFlow<AuthSessionState>
    val currentSession: AuthSessionState
        get() = sessionFlow.value
}
