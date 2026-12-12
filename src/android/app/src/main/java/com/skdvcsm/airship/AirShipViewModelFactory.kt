package com.airship

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider

class AirShipSessionViewModel(
    val container: AppContainer
) : ViewModel()

class AirShipViewModelFactory(
    private val container: AppContainer
) : ViewModelProvider.Factory {
    @Suppress("UNCHECKED_CAST")
    override fun <T : ViewModel> create(modelClass: Class<T>): T {
        if (modelClass.isAssignableFrom(AirShipSessionViewModel::class.java)) {
            return AirShipSessionViewModel(container) as T
        }
        throw IllegalArgumentException("Unknown ViewModel class: ${modelClass.name}")
    }
}
