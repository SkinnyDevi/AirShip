package com.airship.firebase

import android.content.Context
import com.airship.features.auth.AuthService
import com.airship.features.auth.DeviceRegistrySyncing
import com.airship.features.auth.InMemoryAuthService
import com.airship.features.auth.InMemoryDeviceRegistry
import com.airship.features.auth.InMemoryTrustedContactsStore
import com.airship.features.auth.PeerDirectoryLookingUp
import com.airship.features.auth.TrustedContactsSyncing
import com.airship.features.settings.CloudUserAccountStore
import com.airship.features.settings.InMemoryCloudUserAccountStore
import com.google.firebase.FirebaseApp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FirebaseFirestore

data class CloudServicesBundle(
    val authService: AuthService,
    val cloudUserAccountStore: CloudUserAccountStore,
    val deviceRegistry: DeviceRegistrySyncing,
    val peerDirectoryLookup: PeerDirectoryLookingUp,
    val trustedContactsStore: TrustedContactsSyncing,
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
                cloudUserAccountStore = InMemoryCloudUserAccountStore(),
                deviceRegistry = fallbackRegistry,
                peerDirectoryLookup = fallbackRegistry,
                trustedContactsStore = InMemoryTrustedContactsStore(),
                isLiveFirebaseActive = false
            )
        }

        val firestore = FirebaseFirestore.getInstance()
        val networkGuard = FirebaseNetworkGuard(context)
        val firestoreRegistry = FirestoreDeviceRegistry(firestore, networkGuard)
        return CloudServicesBundle(
            authService = FirebaseAuthAdapter(FirebaseAuth.getInstance(), networkGuard),
            cloudUserAccountStore = FirestoreUserAccountStore(firestore, networkGuard),
            deviceRegistry = firestoreRegistry,
            peerDirectoryLookup = firestoreRegistry,
            trustedContactsStore = FirestoreTrustedContactsStore(firestore, networkGuard),
            isLiveFirebaseActive = true
        )
    }
}
