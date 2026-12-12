package com.airship.features.settings.viewmodel

import com.airship.domain.port.core.NetworkTransportPort
import com.airship.features.settings.AppPermissionItem
import com.airship.features.settings.PermissionInspector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class PermissionsUiState(
    val permissionItems: List<AppPermissionItem> = emptyList(),
    val destinationFolderPath: String = "Downloads/AirShip"
)

class PermissionsViewModel(
    private val permissionInspector: PermissionInspector,
    private val networkTransport: NetworkTransportPort
) {
    private val _uiState = MutableStateFlow(
        PermissionsUiState(
            permissionItems = permissionInspector.inspectPermissions(networkTransport.currentNetworkState())
        )
    )
    val uiState: StateFlow<PermissionsUiState> = _uiState.asStateFlow()

    fun refreshPermissions() {
        val items = permissionInspector.inspectPermissions(networkTransport.currentNetworkState())
        _uiState.update { it.copy(permissionItems = items) }
    }
}
