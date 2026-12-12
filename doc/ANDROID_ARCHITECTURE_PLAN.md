# AirShip Android Architecture Migration & Implementation Plan

> **Scope:** Target multi-module Clean Architecture for `src/android`, aligned 1:1 with `src/ios` (`IOS_ARCHITECTURE_PLAN.md`) and governed by [AGENTS.md](../AGENTS.md).

---

## 1. Executive Summary & Current Gaps

While Android already integrates the Rust UniFFI engine (`RustAirShipCoreBridge`, `PeerDirectorySynchronizer`, `TransferSessionCoordinator`, `NsdPortAdvertiser`, `NsdPeerBrowser`, `ForegroundTransferGuard`, `MediaStoreStorageExporter`), several structural gaps limit modularity, testability, and lifecycle safety:

1. **No Compiler-Enforced Module Boundaries**: [settings.gradle.kts](../src/android/settings.gradle.kts) includes only `:app`, and [app/build.gradle.kts](../src/android/app/build.gradle.kts#L55-L67) merges `../corebridge`, `../corebridge/generated`, `../designsystem`, `../features`, `../firebase`, and `../service` into one `java.srcDirs` source set. Features can directly import Firebase, `RustAirShipCoreBridge`, Android SDK APIs, or sibling features.
2. **Monolithic Bridge Interface (ISP Violation)**: [AirShipCoreBridge.kt](../src/android/corebridge/protocols/AirShipCoreBridge.kt) exposes ~35 methods across identity, discovery, peer directory, sending, and receiving—including redundant alias methods (`acceptIncomingPackage`/`downloadIncomingItems`, `declineIncomingPackage`/`rejectIncomingPackage`, `observeNetworkStatus`/`observeNetworkState`, `updateLocalDeviceAlias`/`updateLocalAlias`).
3. **Activity-Scoped Composition & Lifecycle Bug**: [MainActivity.kt](../src/android/app/src/main/java/com/skdvcsm/airship/MainActivity.kt#L217-L295) instantiates `RustAirShipCoreBridge`, `AccountDeviceRegistryCoordinator`, `TrustedContactsSyncCoordinator`, and every `ViewModel` inside `onCreate()`, and relies on a local `wasStoppedInBackground` flag in `onResume()`/`onStop()`. Configuration changes recreate `MainActivity`, tearing down sockets/NSD and resetting ViewModel state.
4. **Bidirectional Transfer Mode Workaround**: `MainActivity.kt` uses `TransferModeSyncEffects` (`LaunchedEffect` ping-pong) to synchronize `selectedMode` between `HomeViewModel`, `SendViewModel`, and `ReceiveViewModel`.
5. **Cloud Profile & Receive Parity Gaps**:
   - [FirebaseAppBootstrap.kt](../src/android/firebase/FirebaseAppBootstrap.kt) wires `FirebaseAuthAdapter`, `FirestoreDeviceRegistry`, and `FirestoreTrustedContactsStore`, but lacks `FirestoreUserAccountStore` and `SessionAwareUserAccountStore` (present on iOS).
   - [ReceiveViewModel.kt](../src/android/features/receive/ReceiveViewModel.kt) lacks auth-session awareness, own-account device exclusion, and haptic feedback integration.
6. **Monolithic Settings & Flat Feature Folders**: [SettingsViewModel.kt](../src/android/features/settings/SettingsViewModel.kt) (383 lines) mixes navigation (`SettingsDestination`), profile persistence, auth/sign-out/account deletion orchestration, permissions inspection, appearance preferences, and network diagnostics in one class, with imperative `onLocalIdentityChanged` callbacks back to `MainActivity`.
7. **Legacy `native/` Quarantine**: `src/android/corebridge/native/*` (`NativeAirShipCoreBridge.kt`, `NsdPeerDiscovery.kt`, `TransferWireCodec.kt`) is still compiled inside the `:app` source set.

---

## 2. Target Gradle Multi-Module Topology

### `src/android/settings.gradle.kts`

```kotlin
rootProject.name = "AirShip"
include(
    ":core:bindings",
    ":core:domain",
    ":core:designsystem",
    ":core:bridge",
    ":core:firebase",
    ":feature:transfer",
    ":feature:trustlist",
    ":feature:auth",
    ":feature:settings",
    ":app"
)
```

### Module Dependency Matrix (Compiler-Enforced)

| Module | Type | Allowed Project Dependencies | Forbidden Imports |
| --- | --- | --- | --- |
| `:core:bindings` | Android Library | None (`jna@aar`, `jniLibs/libairship_ffi.so`) | Features, Domain, Firebase, Compose |
| `:core:domain` | **Pure Kotlin/JVM Library** | `kotlinx-coroutines-core` only | `android.*`, Compose, Firebase, `:core:bridge` |
| `:core:designsystem` | Android Compose Library | Compose UI / Material 3 | `:core:bridge`, `:core:firebase`, Features |
| `:core:bridge` | Android Library | `:core:domain`, `:core:bindings` | Compose UI, Firebase, Features |
| `:core:firebase` | Android Library | `:core:domain`, Firebase BoM (`auth`, `firestore`) | Compose UI, `:core:bridge`, Features |
| `:feature:transfer` | Android Compose Library | `:core:domain`, `:core:designsystem` | `:core:bridge`, `:core:firebase`, sibling features |
| `:feature:trustlist` | Android Compose Library | `:core:domain`, `:core:designsystem` | `:core:bridge`, `:core:firebase`, sibling features |
| `:feature:auth` | Android Compose Library | `:core:domain`, `:core:designsystem` | `:core:bridge`, `:core:firebase`, sibling features |
| `:feature:settings` | Android Compose Library | `:core:domain`, `:core:designsystem` | `:core:bridge`, `:core:firebase`, sibling features |
| `:app` | Android Application | All modules (Composition Root only) | Business logic inside `MainActivity` |

### Target Folder Distribution (`src/android/`)

```text
src/android/
├── core/
│   ├── bindings/                      # Generated uniffi.airship_ffi + jniLibs/libairship_ffi.so
│   ├── domain/                        # Pure Kotlin/JVM module
│   │   ├── model/                     # LocalDeviceIdentity, Peer, Manifest, AirShipDomainError, DomainResult<T>, AppLifecyclePhase, RemoteUserDocumentState
│   │   ├── port/                      # Pure port interfaces only (1 interface per file, grouped by core/, auth/, deviceregistry/, trustedcontacts/, userprofile/)
│   │   ├── adapter/                   # Pure in-memory/default port implementations (InMemoryAuthService, AllowAllEmailDomainValidator, etc.)
│   │   ├── coordinator/               # AccountDeviceRegistryCoordinator, AccountSessionValidationCoordinator, TrustedContactsSyncCoordinator
│   │   ├── usecase/                   # SignOutUseCase, DeleteAccountUseCase, UpdateUserProfileUseCase,
│   │   │                              # ResolveAndAddPeerUseCase, EvaluateIncomingPackageUseCase
│   │   └── repository/                # SessionAwareUserProfileRepository (Decorator)
│   ├── designsystem/                  # AirShipTheme, AirShipIcon, BlimpLogo, FloatingBottomBar, PeerRadarView, SegmentedToggle
│   ├── bridge/
│   │   ├── port/                      # Composite AirShipCoreBridge (transition/integration contract)
│   │   ├── adapter/                   # MockAirShipCoreBridge (test double)
│   │   ├── rustcore/                  # port/ (RustCoreControlling) + adapter/ (RustCoreControllerAdapter, FallbackUnavailableRustCore, RustAirShipCoreFacade) + RustCoreMapping, RustCoreCallbacks, PeerDirectorySynchronizer, TransferSessionCoordinator, NetworkTransportCoordinator
│   │   └── platform/                  # model/ + port/ + adapter/ (NsdPortAdvertiser, NsdPeerBrowser, ForegroundTransferGuard (+ TransferForegroundService), AndroidWifiConnectivityMonitor, MulticastLockController, MediaStoreStorageExporter) + NetworkInterfaceRecoveryWorker, AndroidDeviceModelResolver, ContentUriStreamAdapter
│   └── firebase/                      # FirebaseAppBootstrap, FirebaseAuthAdapter, FirestoreUserAccountStore,
│                                      # FirestoreDeviceRegistry, FirestoreTrustedContactsStore
├── feature/
│   ├── transfer/                      # Send + Receive (Tab 1 lands directly on Receive with Send/Receive toggle)
│   │   ├── model/                     # TransferModeOption, StagedItem, ReceivedItem, ReceiveScreenState, PeerSelectionDisplayMode, SendUiState, ReceiveUiState, Intents
│   │   ├── port/                      # Pure protocols: AttachmentStagingPort, ClipboardReading, CameraAccessAuthorizing, HapticFeedbackPort
│   │   ├── adapter/                   # Concrete OS adapters for staging, clipboard, camera & haptics
│   │   ├── viewmodel/                 # SendViewModel, ReceiveViewModel, NearbyPeerSelectorViewModel (pure Kotlin + StateFlow)
│   │   └── ui/                        # Send/Receive Compose screens + Document/Camera/Photo picker adapters
│   ├── trustlist/
│   │   ├── model/                     # TrustListUiState, TrustListFilter, TrustListConfirmationAction
│   │   ├── port/                      # ClipboardWriting
│   │   ├── adapter/                   # SystemClipboardWriter
│   │   ├── viewmodel/                 # TrustListViewModel
│   │   └── ui/                        # TrustListScreen, SignInGate, FilterBar, PeerRow
│   ├── auth/
│   │   ├── model/                     # AuthModels, AuthValidation, AuthUiState
│   │   ├── adapter/                   # DnsEmailDomainValidator (implements Domain EmailDomainValidating)
│   │   ├── viewmodel/                 # AuthViewModel
│   │   └── ui/                        # AuthFlowSheet
│   └── settings/
│       ├── model/                     # SettingsUiState, UserAccountProfile, AppPermissionModels, AppearanceMode, StorageKeys, DisplayCopy
│       ├── port/                      # Pure protocols grouped by appearance/, networkdiscovery/, permissions/, useraccount/
│       ├── adapter/                   # SharedPreferences/Android/CoreBridge adapters
│       ├── viewmodel/                 # SettingsRootViewModel, UserSettingsViewModel, PermissionsViewModel,
│       │                              # LocalNetworkDiscoveryViewModel, AppearanceSettingsViewModel
│       └── ui/                        # SettingsScreen, SettingsSubScreens, UI components
└── app/
    └── src/main/java/com/skdvcsm/airship/
        ├── AirShipApplication.kt      # Owns process-scoped AppContainer
        ├── AppContainer.kt            # Manual constructor DI wiring all ports, adapters & Use Cases
        ├── AppLifecycleCoordinator.kt # ProcessLifecycleOwner -> NetworkTransportPort
        ├── AirShipViewModelFactory.kt # ViewModelProvider.Factory backed by AppContainer
        └── MainActivity.kt            # Edge-to-edge host + Tab/Sheet navigation only
```

---

## 3. Incremental Migration Plan (6 Phases)

Every phase and task below must follow the **TDD workflow (`Red → Implementation → Green → Refactor & Validation`)**: write failing JUnit tests against narrow fake ports or domain contracts first (**Red**), implement the minimal change to satisfy them (**Green**), refactor cleanly under passing tests, and run full validation (`testDebugUnitTest`, `assembleDebug`, and Rust checks if `src/core` changed) before committing.

### Phase 1 — Segregate `AirShipCoreBridge` into 5 Domain Ports (Non-Breaking)
- **Objective**: Eliminate ISP violations and duplicate methods on `AirShipCoreBridge`.
- **Steps**:
  1. Introduce `DomainResult<T>` and `AirShipDomainError` alongside the 5 narrow port interfaces:
     - `LocalIdentityPort` (exposes `val identityStream: StateFlow<LocalDeviceIdentity>`, `currentIdentity()`, `updateAlias`, `updateAvatarEmoji`, `updateDeviceName`, `resetIdentity`).
     - `NetworkTransportPort` (`networkStateStream`, `start`, `stop`, `restart`, `refreshDiscovery`, `handleAppForegrounded`).
     - `PeerDirectoryPort` (`peersStream`, `listPeers`, `addPeer`, `removePeer`, `setPeerTrust`, `revokeCloudTrustSession`).
     - `PackageSenderPort` (`sendPackage`, `cancelOutgoingTransfer`).
     - `PackageReceiverPort` (`incomingPackageEvents`, `downloadItems`, `finishPackage`, `rejectPackage`).
  2. Have `RustAirShipCoreFacade` (renamed from or backed by `RustAirShipCoreBridge`) emit updates on `identityStream: MutableStateFlow<LocalDeviceIdentity>` whenever alias, emoji, device name, or identity reset succeeds.
  3. Temporarily keep `AirShipCoreBridge` as a composite interface extending the 5 ports during transition, then remove redundant aliases (`acceptIncomingPackage`, `declineIncomingPackage`, `observeNetworkStatus`, `updateLocalDeviceAlias`) once call sites migrate.
- **Done Criteria**: Existing unit tests pass using narrow fake ports (`FakeLocalIdentityPort`, `FakePackageSenderPort`, etc.) without stubbing unrelated methods.

### Phase 2 — Process-Scoped `AirShipApplication`, `AppContainer` & Lifecycle Fix
- **Objective**: Fix `MainActivity` configuration-change destruction and remove `TransferModeSyncEffects`.
- **Steps**:
  1. Create `AirShipApplication : Application()` owning a single process-scoped `AppContainer`. Register `android:name="com.skdvcsm.airship.AirShipApplication"` in `AndroidManifest.xml`.
  2. Move `RustAirShipCoreFacade`, cloud services, coordinators, and Use Cases from `MainActivity.onCreate()` into `AppContainer`.
  3. Implement `AppLifecycleCoordinator` implementing `DefaultLifecycleObserver` attached to `ProcessLifecycleOwner.get().lifecycle` (`onStart` -> `NetworkTransportPort.start()` / `handleAppForegrounded()`, `onStop` -> `NetworkTransportPort.stop()`). Remove `wasStoppedInBackground` from `MainActivity`.
  4. Provide ViewModels to `MainActivity` via `AirShipViewModelFactory(appContainer)` (`ViewModelProvider.Factory`) so active transfers and UI state survive rotation and dark/light theme changes.
  5. Hoist `selectedMode: TransferModeOption` (defaulting to `Receive`) to a single parent owner (`TransferShell` / host navigation state) and pass `selectedMode` + `onSelectMode` down to `SendScreen` and `ReceiveScreen`, deleting `TransferModeSyncEffects` (mirroring iOS, which removed `HomeView` / `HomeViewModel` and lands directly on `Receive`).
- **Done Criteria**: Rotating the device or switching system theme keeps the listening port, peer list, and staged/received UI state intact; `MainActivity.kt` contains zero adapter instantiations.

### Phase 3 — Pure Use Cases & Cloud Profile Parity (`:core:firebase`)
- **Objective**: Remove cross-feature callback closures and achieve 1:1 Firestore parity with iOS.
- **Steps**:
  1. Implement Cloud Ports in `:core:domain`: `AuthSessionPort`, `AuthServicePort`, `UserProfilePort`, `DeviceRegistryPort`, `TrustedContactsPort`, `PeerDirectoryLookupPort`, `OwnAccountDeviceProvider`.
  2. Implement `FirestoreUserAccountStore` (reading/writing `users/{uid}` `username`, `email`, `avatarEmoji`, `preferredAppearance`) and `SessionAwareUserProfileRepository` (Decorator routing between `SharedPreferencesUserAccountStore` and `FirestoreUserAccountStore` based on `AuthSessionPort`), matching iOS's `SessionAwareUserAccountStore`.
  3. Extract pure `CoreDomain` Use Cases:
     - `SignOutUseCase`
     - `DeleteAccountUseCase`
     - `UpdateUserProfileUseCase`
     - `ResolveAndAddPeerUseCase`
     - `EvaluateIncomingPackageUseCase`
  4. Update `ReceiveViewModel` to use `EvaluateIncomingPackageUseCase`, `LocalIdentityPort.identityStream`, and a `HapticFeedbackPort` (Android `HapticFeedbackConstants` / `Vibrator` adapter).
  5. Delete `onLocalIdentityChanged` callback chains from `SettingsViewModel` and `MainActivity`—`ReceiveViewModel` and `TrustListViewModel` now react automatically via `LocalIdentityPort.identityStream`.
- **Done Criteria**: Signing in, updating profile/emoji, signing out, and deleting accounts behave identically to iOS and are covered by pure JVM Use Case tests.

### Phase 4 — Feature Standardization & `SettingsViewModel` Decomposition
- **Objective**: Enforce the symmetric 5-folder Hexagonal layout (`model/`, `port/`, `adapter/`, `viewmodel/`, `ui/`) and decompose `SettingsViewModel`.
- **Steps**:
  1. Split `SettingsViewModel` (383 lines) into focused sub-ViewModels matching iOS:
     - `UserSettingsViewModel` (profile, alias, emoji, sign-out via `SignOutUseCase`, deletion via `DeleteAccountUseCase`)
     - `PermissionsViewModel` (`PermissionInspectorPort`)
     - `LocalNetworkDiscoveryViewModel` (`NetworkTransportPort`, `LocalIdentityPort`)
     - `AppearanceSettingsViewModel` (`AppearancePreferencesPort`)
     - Keep `SettingsDestination` navigation state in Compose (`ui/`), not inside ViewModels.
  2. Refactor `transfer` (`Send`, `Receive`), `trustlist`, `auth`, and `settings` into `model/`, `port/` (pure interfaces only), `adapter/` (concrete OS/bridge implementations), `viewmodel/`, and `ui/`.
  3. Ensure **zero** `android.content.Context`, `Uri`, `Compose`, or `Firebase` imports inside any `viewmodel/` file. Convert `Uri` metadata in UI-layer picker adapters (`SendDocumentPicker`, `SendCameraCapture`) into pure domain `StagedAttachmentInput` models before calling `SendViewModel`.
- **Done Criteria**: Every ViewModel is unit-testable on the JVM with zero Robolectric/Android framework mocks.

### Phase 5 — Quarantine Legacy `native/` & Align `CoreBridge` Collaborators
- **Objective**: Decouple dead Kotlin socket code and keep shared rules in `src/core/domain`.
- **Steps**:
  1. Move `corebridge/native/*` (`NativeAirShipCoreBridge.kt`, `NsdPeerDiscovery.kt`, `TransferWireCodec.kt`) out of `:core:bridge` (either remove or isolate in a non-shipped archive/test source set).
  2. Verify `RustAirShipCoreFacade`, `PeerDirectorySynchronizer`, and `TransferSessionCoordinator` delegate trust evaluation (`evaluate_sender_trust`) and peer metadata/placeholder-fingerprint rules to Rust `src/core` without duplicating domain rules in Kotlin.
  3. Ensure all `rustcore/` blocking FFI calls run under an injected `CoroutineDispatcher` (`Dispatchers.IO`) and protect mutable state with `Mutex` or `StateFlow.update`.
- **Done Criteria**: Production APK contains zero references to `NativeAirShipCoreBridge`; `RustCoreBridgeTest` passes against `RustAirShipCoreFacade`.

### Phase 6 — Enforce Multi-Module Gradle Build & Release Verification
- **Objective**: Lock down architectural boundaries at compile time.
- **Steps**:
  1. Create `build.gradle.kts` files for `:core:bindings`, `:core:domain` (`kotlin("jvm")`), `:core:designsystem`, `:core:bridge`, `:core:firebase`, `:feature:transfer`, `:feature:trustlist`, `:feature:auth`, and `:feature:settings`.
  2. Update `src/android/settings.gradle.kts` to include all 10 modules and update `src/android/app/build.gradle.kts` to remove `../corebridge`, `../designsystem`, `../features`, `../firebase`, and `../service` from `java.srcDirs`, replacing them with `project(":...")` dependencies.
  3. Move `src/android/app/src/main/jniLibs` into `:core:bindings` (or keep packaged cleanly for `:app`) and verify `proguard-rules.pro` preserves `com.sun.jna.**` and `uniffi.**` under `isMinifyEnabled = true`.
- **Done Criteria**: Attempting to import `com.airship.firebase.*` or `androidx.compose.*` inside `:core:domain` or `com.airship.corebridge.*` inside `:feature:*` fails compilation.

---

## 4. Android Design Patterns & Coding Conventions Checklist

- **Mandatory TDD Development Flow (`Red → Implementation → Green → Validation`)**:
  - **Red**: Write failing JUnit tests first (testing pure `CoreDomain` Use Cases and ViewModels with narrow fake ports such as `FakeLocalIdentityPort` or `FakePackageSenderPort`, plus coroutine `StandardTestDispatcher` / `UnconfinedTestDispatcher`) and confirm failure.
  - **Implementation → Green**: Write the minimal Kotlin production code to turn the tests green without bypassing ports or architectural boundaries.
  - **Refactor & Validation**: Refactor under green tests and validate the full module suite (`./src/android/gradlew -p src/android testDebugUnitTest assembleDebug` and `cargo test --workspace` when `src/core` changes).
- **Unidirectional Data Flow (UDF)**: Each screen's `ViewModel` exposes one `StateFlow<*UiState>` (`MutableStateFlow.asStateFlow()`) and mutates state exclusively via `_uiState.update { ... }` in response to explicit UI intents or domain flows.
- **Immutability & Concurrency**:
  - Prefer `val` everywhere; use immutable `data class` / `sealed interface` for state and intents.
  - Isolate shared mutable state inside Kotlin `Mutex` or `StateFlow.update` on `CoroutineScope(SupervisorJob() + ioDispatcher)`.
  - Always inject `CoroutineDispatcher` (defaulting to `Dispatchers.IO`) for unit test determinism.
- **Zero Unhandled Crashes**:
  - **Ban `!!`** across all Kotlin files.
  - Wrap FFI and network boundaries in `DomainResult<T>` (`Success` / `Failure(AirShipDomainError)`).
- **Function Granularity & Complexity**:
  - Bottom-up file ordering: constants/primitives -> pure helper functions -> domain/state models -> orchestrators/ViewModels.
  - Max **20 lines** of executable code per function, max cyclomatic complexity **4**, max indentation depth **2** (use `?: return` / `?: continue` early returns).
  - Single level of abstraction per function; enforce Law of Demeter (no `a.b().c().d()` chaining).
- **Platform Mandates**:
  - Keep `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `NEARBY_WIFI_DEVICES` (`neverForLocation`), `MulticastLock` scoped strictly to active discovery, `ForegroundService` (`connectedDevice` / `dataSync`) for active transfers, and `MediaStore` / SAF export.
  - Follow small, incremental commits per sub-task.

---

## 5. Verification Commands

Run after every phase (plus Rust checks whenever `src/core` changes):

```bash
# 1. Rust Core (if src/core was modified)
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# 2. Android Unit Tests & Debug APK Build
./src/android/gradlew -p src/android testDebugUnitTest
./src/android/gradlew -p src/android assembleDebug
```
