package com.airship.features.settings.viewmodel

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.airship.corebridge.NetworkInterfaceState
import com.airship.domain.model.DomainResult
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.core.NetworkTransportPort
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class LocalNetworkDiscoveryUiState(
    val networkState: NetworkInterfaceState = NetworkInterfaceState.Active,
    val certificateFingerprint: String = "",
    val isRestarting: Boolean = false,
    val errorDescription: String? = null
)

class LocalNetworkDiscoveryViewModel(
    private val networkTransport: NetworkTransportPort,
    private val identityPort: LocalIdentityPort
) : ViewModel() {

    private val _uiState = MutableStateFlow(
        LocalNetworkDiscoveryUiState(
            networkState = networkTransport.currentNetworkState(),
            certificateFingerprint = identityPort.currentIdentity().fingerprintHex
        )
    )
    val uiState: StateFlow<LocalNetworkDiscoveryUiState> = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            networkTransport.networkStateStream.collect { state ->
                _uiState.update { it.copy(networkState = state) }
            }
        }
        viewModelScope.launch {
            identityPort.identityStream.collect { identity ->
                _uiState.update { it.copy(certificateFingerprint = identity.fingerprintHex) }
            }
        }
    }

    fun restartNetworkDiscovery() {
        if (_uiState.value.isRestarting) return
        viewModelScope.launch {
            _uiState.update { it.copy(isRestarting = true, errorDescription = null) }
            val result = networkTransport.restart()
            _uiState.update {
                it.copy(
                    networkState = networkTransport.currentNetworkState(),
                    isRestarting = false,
                    errorDescription = (result as? DomainResult.Failure)?.error?.description
                )
            }
        }
    }
}
