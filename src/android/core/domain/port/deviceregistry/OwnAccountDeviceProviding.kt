package com.airship.features.auth

import kotlinx.coroutines.flow.StateFlow

interface OwnAccountDeviceProviding {
    val ownAccountDeviceIds: StateFlow<Set<String>>
}
