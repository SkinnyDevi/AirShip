package com.airship

import android.content.Context
import com.airship.corebridge.AirShipCoreBridge
import com.airship.corebridge.platform.AndroidTransferVibrator
import com.airship.corebridge.rustcore.RustAirShipCoreBridge
import com.airship.corebridge.rustcore.RustAirShipCoreFacade
import com.airship.domain.lifecycle.AppLifecycleCoordinator
import com.airship.domain.port.core.LocalIdentityPort
import com.airship.domain.port.core.NetworkTransportPort
import com.airship.domain.port.core.PackageReceiverPort
import com.airship.domain.port.core.PackageSenderPort
import com.airship.domain.port.core.PeerDirectoryPort
import com.airship.domain.usecase.EvaluateIncomingPackageUseCase
import com.airship.domain.usecase.ResolveAndAddPeerUseCase
import com.airship.domain.usecase.SignOutUseCase
import com.airship.features.auth.AccountDeviceRegistryCoordinator
import com.airship.features.auth.AuthViewModel
import com.airship.features.auth.DnsEmailDomainValidator
import com.airship.features.auth.TrustedContactsSyncCoordinator
import com.airship.features.receive.ReceiveViewModel
import com.airship.features.send.SendViewModel
import com.airship.features.settings.AndroidPermissionInspector
import com.airship.features.settings.SettingsViewModel
import com.airship.features.settings.SharedPreferencesAppearanceStore
import com.airship.features.settings.SharedPreferencesUserAccountStore
import com.airship.features.settings.formattedAppVersionDescription
import com.airship.features.trustlist.TrustListViewModel
import com.airship.firebase.FirebaseAppBootstrap
import com.skdvcsm.airship.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

class AppContainer(appContext: Context) {
    val applicationScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    val coreBridge: AirShipCoreBridge = RustAirShipCoreBridge(appContext)
    val coreFacade: RustAirShipCoreFacade = RustAirShipCoreFacade(coreBridge)

    val localIdentityPort: LocalIdentityPort get() = coreFacade
    val networkTransportPort: NetworkTransportPort get() = coreFacade
    val peerDirectoryPort: PeerDirectoryPort get() = coreFacade
    val packageSenderPort: PackageSenderPort get() = coreFacade
    val packageReceiverPort: PackageReceiverPort get() = coreFacade

    val userAccountStore = SharedPreferencesUserAccountStore(appContext)
    val appearanceStore = SharedPreferencesAppearanceStore(appContext)
    val permissionInspector = AndroidPermissionInspector(appContext)
    val cloudServices = FirebaseAppBootstrap.createCloudServices(appContext)
    val transferVibrator = AndroidTransferVibrator(appContext)
    val emailDomainValidator = DnsEmailDomainValidator()

    val deviceRegistryCoordinator = AccountDeviceRegistryCoordinator(
        coreBridge = coreBridge,
        registry = cloudServices.deviceRegistry
    )

    private var onTrustContactsReconciled: () -> Unit = {}

    val trustedContactsCoordinator = TrustedContactsSyncCoordinator(
        coreBridge = coreBridge,
        authSessionProvider = cloudServices.authService,
        trustedContactsStore = cloudServices.trustedContactsStore,
        onContactsReconciled = { onTrustContactsReconciled() }
    )

    val evaluateIncomingPackageUseCase = EvaluateIncomingPackageUseCase(
        authSessionProvider = cloudServices.authService,
        peerDirectoryPort = peerDirectoryPort
    )

    val resolveAndAddPeerUseCase = ResolveAndAddPeerUseCase(
        identityPort = localIdentityPort,
        peerDirectoryPort = peerDirectoryPort,
        peerDirectoryLookup = cloudServices.peerDirectoryLookup,
        onSyncUpsertContact = { record -> trustedContactsCoordinator.syncUpsertContact(record) }
    )

    val signOutUseCase = SignOutUseCase(
        peerDirectoryPort = peerDirectoryPort,
        authService = cloudServices.authService,
        onUnregisterCurrentDevice = ::unregisterCurrentDeviceForActiveSession,
        onRevokeLocalSavedPeers = { trustedContactsCoordinator.revokeLocalSavedPeers() }
    )

    val sendViewModel = SendViewModel(
        coreBridge = coreBridge,
        transferConfirmationAlert = transferVibrator
    )

    val receiveViewModel = ReceiveViewModel(
        coreBridge = coreBridge,
        incomingPackageAlert = transferVibrator,
        transferConfirmationAlert = transferVibrator,
        authSessionProvider = cloudServices.authService,
        evaluateIncomingPackageUseCase = evaluateIncomingPackageUseCase
    )

    val trustListViewModel = TrustListViewModel(
        coreBridge = coreBridge,
        authSessionProvider = cloudServices.authService,
        peerDirectoryLookup = cloudServices.peerDirectoryLookup,
        ownAccountDeviceProvider = deviceRegistryCoordinator,
        trustedContactsCoordinator = trustedContactsCoordinator
    )

    val settingsViewModel = SettingsViewModel(
        coreBridge = coreBridge,
        appearanceStore = appearanceStore,
        userAccountStore = userAccountStore,
        cloudUserAccountStore = cloudServices.cloudUserAccountStore,
        permissionInspector = permissionInspector,
        authService = cloudServices.authService,
        emailDomainValidator = emailDomainValidator,
        deviceRegistryCoordinator = deviceRegistryCoordinator,
        trustedContactsCoordinator = trustedContactsCoordinator,
        appVersionDescription = formattedAppVersionDescription(
            shortVersion = appContext.getString(R.string.app_version_name),
            buildIdentifier = appContext.getString(R.string.app_build_hash)
        ),
        onLocalIdentityChanged = {
            trustListViewModel.loadPeers()
        }
    )

    val appLifecycleCoordinator = AppLifecycleCoordinator(
        networkTransport = networkTransportPort,
        onForegroundSessionCheck = { settingsViewModel.verifyCloudSessionOnForeground() }
    )

    init {
        onTrustContactsReconciled = { trustListViewModel.loadPeers() }
        trustedContactsCoordinator.startObserving(applicationScope)
        receiveViewModel.startObserving()
        bootstrapPersistedIdentity()
    }

    fun createAuthViewModel(onAuthenticated: () -> Unit): AuthViewModel =
        AuthViewModel(
            authService = cloudServices.authService,
            emailDomainValidator = emailDomainValidator,
            onAuthenticated = { _ -> onAuthenticated() }
        )

    private suspend fun unregisterCurrentDeviceForActiveSession() {
        val activeSession = cloudServices.authService.currentSession
        val uid = activeSession.currentAccount?.uid
        if (uid != null) {
            deviceRegistryCoordinator.unregisterCurrentDevice(uid)
        } else {
            deviceRegistryCoordinator.clearLocalDeviceCache()
        }
    }

    private fun bootstrapPersistedIdentity() {
        applicationScope.launch {
            val savedProfile = userAccountStore.loadProfile(localIdentityPort.currentIdentity().displayAlias)
            if (savedProfile.username.isNotBlank() &&
                savedProfile.username != localIdentityPort.currentIdentity().displayAlias
            ) {
                localIdentityPort.updateAlias(savedProfile.username)
            }
            if (savedProfile.avatarEmoji.isNotBlank() &&
                savedProfile.avatarEmoji != localIdentityPort.currentIdentity().avatarEmoji
            ) {
                localIdentityPort.updateAvatarEmoji(savedProfile.avatarEmoji)
            }
            receiveViewModel.refreshLocalIdentity()
        }
    }
}
