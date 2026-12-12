package com.airship

import android.app.Application
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.airship.domain.model.AppLifecyclePhase
import kotlinx.coroutines.launch

class AirShipApplication : Application() {
    lateinit var appContainer: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        appContainer = AppContainer(applicationContext)
        ProcessLifecycleOwner.get().lifecycle.addObserver(
            object : DefaultLifecycleObserver {
                override fun onStart(owner: LifecycleOwner) {
                    appContainer.applicationScope.launch {
                        appContainer.appLifecycleCoordinator.handlePhaseChange(AppLifecyclePhase.Foreground)
                    }
                }

                override fun onStop(owner: LifecycleOwner) {
                    appContainer.applicationScope.launch {
                        appContainer.appLifecycleCoordinator.handlePhaseChange(AppLifecyclePhase.Background)
                    }
                }
            }
        )
    }
}
