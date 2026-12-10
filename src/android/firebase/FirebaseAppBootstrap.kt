package com.airship.firebase

import android.content.Context
import com.airship.features.auth.AuthService
import com.airship.features.auth.DeviceRegistrySyncing
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.auth.InMemoryDeviceRegistry
import com.airship.features.auth.PeerDirectoryLookingUp
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore

data class CloudServicesBundle(
    val authService: AuthService,
    val deviceRegistry: DeviceRegistrySyncing,
    val peerDirectoryLookup: PeerDirectoryLookingUp,
    val isLiveFirebaseActive: Boolean
)

object FirebaseAppBootstrap {
    fun createCloudServices(context: Context): CloudServicesBundle {
        val firebaseInitialized = runCatching {
            FirebaseApp.getApps(context).isNotEmpty() || FirebaseApp.initializeApp(context) != null
        }.getOrDefault(false)

        if (!firebaseInitialized) {
            val fallbackRegistry = InMemoryDeviceRegistry()
            return CloudServicesBundle(
                authService = InMemoryAuthService(),
                deviceRegistry = fallbackRegistry,
                peerDirectoryLookup = fallbackRegistry,
                isLiveFirebaseActive = false
            )
        }

        val firestoreRegistry = FirestoreDeviceRegistry(FirebaseFirestore.getInstance())
        return CloudServicesBundle(
            authService = FirebaseAuthAdapter(FirebaseAuth.getInstance()),
            deviceRegistry = firestoreRegistry,
            peerDirectoryLookup = firestoreRegistry,
            isLiveFirebaseActive = true
        )
    }
}
