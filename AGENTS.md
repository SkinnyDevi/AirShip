## 1. Project Overview & Core Language Selection

AirShip is a native cross-platform peer-to-peer (P2P) local file and text sharing application for iOS and Android with a cryptographic trust-list permission layer.

* **Core Engine (`src/core` — Rust + UniFFI)**: Handles Ed25519 identity keys, atomic JSON persistence, trust evaluation, canonical `0x01`–`0x09` framed TCP streaming, and chunked file I/O without garbage-collection pauses (mTLS 1.3 and UDP fallback discovery are planned extensions on top of the active TCP transport).
* **iOS Client (`src/ios` — Swift 6 + SwiftUI)**: Implements native iOS UI, platform permissions, Bonjour discovery (`Network`/`dnssd`), background task assertions, and lifecycle hooks consuming `AirShipCoreFFI.xcframework` via `AirShipCoreBridge` (`RustAirShipCoreFacade`).
* **Android Client (`src/android` — Kotlin 2 + Jetpack Compose)**: Implements Material 3 / custom Compose UI, `NsdManager` discovery, `MulticastLock`, foreground transfer services, and scoped storage APIs (`MediaStore` / SAF) consuming `libairship_ffi.so` via `:core:bridge` (`RustAirShipCoreFacade`).

| Layer | Technology | Responsibility | Binding Mechanism |
| --- | --- | --- | --- |
| Shared Core | Rust (2024 Edition) | Identity, Storage, Trust Engine, Framed TCP I/O | UniFFI Procedural Macros (`0.28`) |
| iOS Native | Swift 6, SwiftUI | UI Rendering, Bonjour (`dnssd`), File Picker, Lifecycle | `AirShipCoreFFI.xcframework` + `AirShipCoreBindings` (`airship_ffi.swift`) |
| Android Native | Kotlin 2, Compose | UI Rendering, `NsdManager`, `MulticastLock`, Scoped Storage | JNI (`libairship_ffi.so`) + JNA AAR (`airship_ffi.kt`) |

Rust outperforms Kotlin Multiplatform (KMP) and C++ for AirShip because P2P file transfer requires identical low-level TCP/QUIC socket behavior, raw multicast UDP packet handling, and zero-copy byte streaming across both OS kernels.

## 2. Symmetric Multi-Module Architecture & Repository Structure

All agent-generated code must enforce a **symmetric 5-layer Clean Architecture** across `src/core`, `src/ios`, and `src/android`, using compiler-enforced module boundaries (SwiftPM targets on iOS, Gradle subprojects on Android).

### Symmetric 5-Layer Dependency DAG

```text
                    ┌─────────────────────────────────────────┐
                    │     5. App Shell & Composition Root     │
                    │  iOS: AirShipApp (App target)           │
                    │  Android: :app (Application + Activity) │
                    └──────┬──────────────┬──────────────┬────┘
                           │              │              │
          ┌────────────────▼───┐   ┌──────▼──────┐  ┌────▼──────────────────┐
          │ 4. Feature Modules │   │ 3a. Bridge  │  │ 3b. Cloud / Firebase  │
          │ :feature:transfer  │   │:core:bridge │  │   :core:firebase      │
          │ :feature:trustlist │   │ (RustCore + │  │ (Auth, Profile,       │
          │ :feature:auth      │   │  Platform)  │  │  Devices, Contacts)   │
          │ :feature:settings  │   └──────┬──────┘  └────┬──────────────────┘
          └───────┬──────┬─────┘          │              │
                  │      │                │              │
        ┌─────────▼──┐  ┌▼────────────────▼──────────────▼─┐
        │3c. Design  │  │        2. Core Domain            │
        │   System   │  │  :core:domain / AirShipDomain    │
        │:core:ui    │  │  • Pure models & typed errors    │
        └────────────┘  │  • 5 Segregated Core Ports       │
                        │  • Cloud & OS Ports              │
                        │  • Cross-feature Use Cases       │
                        └─────────────────┬────────────────┘
                                          │ (implemented by :core:bridge)
                        ┌─────────────────▼────────────────┐
                        │     1. Rust Core (src/core)      │
                        │  AirShipCoreFFI / libairship_ffi │
                        └──────────────────────────────────┘
```

**Hard Compiler-Enforced Dependency Rules:**
1. **Pure Domain (`AirShipDomain` / `:core:domain`)**: Must have **zero** UI framework imports (`SwiftUI`, `UIKit`, `Compose`), **zero** cloud SDK imports (`FirebaseAuth`, `FirebaseFirestore`), and **zero** OS platform imports (`Android SDK`, `PhotosUI`, `Network`, `AVFoundation`).
2. **Feature Isolation (`Feature*` / `:feature:*`)**: Feature modules may depend **only** on `AirShipDomain` (`:core:domain`) and `AirShipDesignSystem` (`:core:designsystem`). Features must **never** import `CoreBridge`, `CloudFirebase`, or any sibling feature module.
3. **Infrastructure Isolation (`AirShipCoreBridge` / `:core:bridge` & `AirShipCloudFirebase` / `:core:firebase`)**: Infrastructure modules depend downward on `AirShipDomain` (`:core:domain`) to implement its ports and translate external SDK types/errors at the boundary. They never depend on UI or feature modules.
4. **Composition Root Exclusivity (`AirShipApp` / `:app`)**: Only the top-level App Shell sees all modules and instantiates concrete adapters inside `AppContainer`.

### Root Architecture (`src/`)

All code must strictly follow this three-folder root architecture under `src`:

* **`src/core`**: Rust workspace containing domain logic, networking, persistence, and FFI definitions:
  * `src/core/primitives`: Byte buffers, SHA-256 byte/file hashing, cryptographic hash wrappers, peer IDs, and error types.
  * `src/core/domain`: Peer entities, trust-list models, package manifests, trust evaluation rules, sender-trust matching (`isTrustedSender`), and peer metadata merge / placeholder-fingerprint reconciliation rules. *(Shared domain rules must live here rather than being duplicated in Swift or Kotlin ViewModels.)*
  * `src/core/crypto`: Ed25519 keypair generation (`Ed25519IdentityGenerator`), persistent `FileDeviceIdentityStore` (`identity.json`), and certificate pin models.
  * `src/core/network`: Canonical `0x01`–`0x09` JSON wire codec, `TcpTransferClient`, and `TcpPackageReceiver` (binding TCP and returning the assigned port to OS-native discovery; mTLS 1.3 and UDP fallback beacons planned).
  * `src/core/storage`: Atomic file-backed persistence (`FileStorageEngine` for `peers.json` and `transfer_logs.json`) and in-memory test stores.
  * `src/core/ffi`: Thin UniFFI (`0.28`) boundary (`AirShipCoreController`, callback interfaces, and optional `bindgen-cli` binary) exposing thread-safe operations to Swift and Kotlin.

### Symmetric Client Distribution (`src/ios` & `src/android`)

Both platforms mirror the exact same module boundaries and internal folder structures:

| Module Role | iOS SwiftPM Target (`src/ios/Package.swift`) | Android Gradle Subproject (`src/android/settings.gradle.kts`) |
| --- | --- | --- |
| **Native Binary & Bindings** | `AirShipCoreFFI` (`.xcframework`) + `AirShipCoreBindings` (`swiftLanguageMode(.v5)`) | `jniLibs/libairship_ffi.so` + `:core:bindings` (`uniffi.airship_ffi`) |
| **Pure Domain & Ports** | `AirShipDomain` | `:core:domain` |
| **Design System** | `AirShipDesignSystem` | `:core:designsystem` |
| **Core Bridge (Rust + OS)** | `AirShipCoreBridge` | `:core:bridge` |
| **Cloud / Firebase Adapters** | `AirShipCloudFirebase` | `:core:firebase` |
| **Transfer Feature (Send, Receive)** | `FeatureTransfer` | `:feature:transfer` |
| **Trust List Feature** | `FeatureTrustList` | `:feature:trustlist` |
| **Auth Feature** | `FeatureAuth` | `:feature:auth` |
| **Settings Feature** | `FeatureSettings` | `:feature:settings` |
| **Composition Root & App Shell** | `AirShipApp` (`AirShipApp.swift` + `AppContainer` + `AppLifecycleCoordinator`) | `:app` (`AirShipApplication` + `MainActivity` + `AppContainer` + `AppLifecycleCoordinator`) |

#### Symmetric `CoreDomain` (`AirShipDomain` / `:core:domain`) Internal Layout

`AirShipDomain` (`:core:domain`) separates pure models, ports, in-memory/default adapters, coordinators, and use cases:

```text
domain/ (or Domain/)
├── model/             # Pure entities, typed errors, constants, UseCase/Lifecycle result models
├── port/              # Pure port protocols/interfaces only (1 protocol per file, grouped by subdomain)
│   ├── core/          # LocalIdentityPort, NetworkTransportPort, PeerDirectoryPort, PackageSenderPort, PackageReceiverPort
│   ├── auth/          # AuthSessionProviding, AuthSessionValidating, AccountDocumentExistenceObserving, PasswordResetSending, EmailDomainValidating, AuthAuthenticating
│   ├── deviceregistry/# DeviceRegistrySyncing, PeerDirectoryLookingUp, OwnAccountDeviceProviding, AccountDeviceSessionManaging
│   ├── trustedcontacts/# TrustedContactsSyncing, TrustedContactsCoordinating, TrustedContactsAccountManaging
│   └── userprofile/   # UserAccountReading, UserAccountWriting, UserProfilePort
├── adapter/           # Pure domain in-memory/default port implementations (InMemoryAuthService, InMemoryAuthSessionProvider, InMemoryDeviceRegistry, InMemoryTrustedContactsStore, AllowAllEmailDomainValidator)
├── coordinator/       # Stateful cross-port coordinators (AccountDeviceRegistryCoordinator, AccountSessionValidationCoordinator, TrustedContactsSyncCoordinator)
├── usecase/           # Pure application interactors (SignOutUseCase, DeleteAccountUseCase, UpdateUserProfileUseCase, ResolveAndAddPeerUseCase, EvaluateIncomingPackageUseCase)
├── repository/        # SessionAwareUserProfileRepository (Decorator)
├── lifecycle/         # AppLifecycleCoordinator
└── localization/      # AirShipLocalization + String Catalog
```

#### Symmetric `CoreBridge` Internal Layout

Both `AirShipCoreBridge` (iOS) and `:core:bridge` (Android) enforce Hexagonal `model/` + `port/` + `adapter/` separation:

```text
corebridge/ (or CoreBridge/)
├── generated/         # Gitignored UniFFI output (airship_ffi.swift / airship_ffi.kt) — never hand-edit
├── port/              # Composite AirShipCoreBridgeProtocol (legacy/integration contract)
├── adapter/           # MockAirShipCoreBridge (test double)
├── rustcore/          # Thin Rust FFI composition implementing the 5 Core Ports
│   ├── port/          # RustCoreControlling protocol
│   ├── adapter/       # RustCoreControllerAdapter, FallbackUnavailableRustCore, RustAirShipCoreFacade
│   ├── RustCoreMapping                # Pure FFI <-> Domain model & error mappers
│   ├── RustCoreCallbacks              # Progress & incoming package event callback bridges
│   ├── PeerDirectorySynchronizer      # Reconciles local/cloud peers with mDNS/NSD discovery
│   ├── TransferSessionCoordinator     # Coordinates send/receive flows + OS background assertions
│   └── NetworkTransportCoordinator    # Coordinates listener port, advertiser & recovery worker
└── platform/          # OS-only adapters implementing Domain/Bridge platform contracts
    ├── model/         # BackgroundTaskToken, DiscoveredPeerRecord, ResolvedPeerEndpoint, NetworkRecoveryPolicy, NetworkPathEvent
    ├── port/          # BonjourPortAdvertising, PeerBrowserProtocol, PeerEndpointResolving, BackgroundTaskAsserting, NetworkPathMonitoring, RecoveryDelayScheduling
    ├── adapter/       # BonjourPortAdvertiser, BonjourPeerBrowser, BonjourEndpointResolver, BackgroundTransferAssertion, LiveNetworkPathMonitor, LiveRecoveryDelayScheduler / Android Nsd*, MulticastLock, ForegroundTransferGuard, MediaStoreStorageExporter
    └── ...            # NetworkInterfaceRecoveryWorker, AppleDeviceModelResolver / AndroidDeviceModelResolver, TcpTransportParameters
```

* **Legacy `Native/` Quarantine**: Legacy Swift-only (`CoreBridge/Native`, structured with `Model/`, `Port/`, `Adapter/`, `TransferWireCodec/`) and Kotlin-only (`corebridge/native`) transport/codec implementations must remain decoupled and excluded from production targets (`AirShipApp` / `:app`), kept only if needed for archival reference or isolated tests until removed.

#### Symmetric Feature Module Internal Layout

Every feature module (`transfer`, `trustlist`, `auth`, `settings`) uses the exact same 5-folder Hexagonal layout on both iOS and Android:

```text
feature/<name>/
├── model/             # Immutable UiState, screen-local value objects, display/storage constants
├── port/              # Feature-local pure port protocols only (1 protocol per file, grouped by subdomain when needed)
├── adapter/           # Concrete OS / CoreBridge implementations of feature ports (Clipboard, Haptics, Staging, Camera, Permissions, Appearance/Account stores, DNS validator)
├── viewmodel/         # Pure UDF ViewModels (depend only on Domain/Feature ports & Use Cases; zero SwiftUI/Compose imports)
└── ui/                # SwiftUI Views / Compose Screens + thin OS picker/camera UI adapters
```

* **`feature/transfer` (`FeatureTransfer` / `:feature:transfer`)**: Houses `Send` (multi-source staging for Photos, Camera, Files, Text + radar/list peer selector) and `Receive` (listening radar state, incoming manifest queue, selective & batch download controls, and completion summary with `"Sender: <alias>"`). Tab 1 lands directly on `Receive` with the top `Send` / `Receive` segmented toggle.
* **`feature/trustlist` (`FeatureTrustList` / `:feature:trustlist`)**: Houses auth-gated Trust List management, peer search/filtering, inline `+` `USER_NAME_ID` drawer, heart trust toggles, and peer deletion.
* **`feature/auth` (`FeatureAuth` / `:feature:auth`)**: Houses sign-in / sign-up / password-reset flows, validation rules, and modal auth sheet presentation.
* **`feature/settings` (`FeatureSettings` / `:feature:settings`)**: Houses modular sub-ViewModels and screens for `UserSettings` (profile, alias, emoji, sign-out, account deletion), `Permissions`, `LocalNetworkDiscovery` (diagnostics & interface restart), and `Appearance` preferences.

## 3. System Architecture & P2P Protocol (LocalSend Model)

AirShip operates entirely offline over local area networks (Wi-Fi LAN, Hotspot, or Wi-Fi Direct) without central relay servers.

**Cryptographic Identity & Discovery**

1. **Identity Generation**: On first launch, **src/core** generates a persistent Ed25519 keypair and derives a human-readable user identifier (`USER_NAME_ID`) alongside a SHA-256 public key fingerprint.
2. **Service Broadcast**: The device registers an mDNS service (`_airship._tcp.local.`) advertising its port, alias, protocol version, and public key fingerprint.
3. **Fallback Discovery**: If multicast DNS is blocked by router client isolation, **src/core** broadcasts periodic UDP beacons on port 53317 and allows direct lookup via the Trust List search bar.

**Trust List & Permission Evaluation Flow**

1. **Handshake & Verification (Target mTLS Spec)**: Target protocol upgrades connections to mutual TLS (mTLS) 1.3 where both peers validate Ed25519-signed X.509 certificates against local storage. *(Current wire status: `src/core/network` and `src/android` use framed TCP with `0x01`–`0x09` headers and camelCase JSON payloads; mTLS 1.3 upgrade and UDP 53317 fallback beacons are pending.)*
2. **Manifest Exchange**: The sender transmits a JSON package manifest (`WirePackageManifest`, frame `0x01`) listing file names, byte sizes, MIME types (Photos, Camera media, Files, or Pasted Text), and SHA-256 checksums.
3. **Trusted Peer Fast-Path (Auto-Download)**: If the local user has an active authenticated Firebase session and the sender's verified public key fingerprint has an active trust flag (solid heart icon in the Trust List), `AirShipCoreController::evaluate_sender_trust` authorizes `HTTP 200 OK` fast-path streaming directly to local storage *(note: `TcpPackageReceiver` currently emits `ManifestPending { status: 202 }` for explicit receiver approval while fast-path auto-accept wiring is finalized)*.
4. **Untrusted / Unauthenticated Gatekeeping (Manual Approval)**: If the local user is not signed in with Firebase, or if the sender is not trusted (outlined heart icon or unknown peer), **src/core** returns `HTTP 202 Accepted (Pending Approval)` and pauses the stream. Adding trusted peers and authorizing automatic downloads are strictly gated behind an authenticated Firebase account.
5. **User Resolution**: The receiver UI transitions to "Package Received!" displaying the manifest items with individual download buttons (selective `0x03 RequestItems`) and a "Download All" button, verifying byte sizes and SHA-256 checksums on every item.

## 4. UI Architecture & Screen Specifications

Both **src/ios** and **src/android** must implement a unified layout driven by state machines in **src/core**:

* **Global Bottom Navigation Bar**: A persistent floating pill at the bottom of all screens containing three tabs: Transfer (Blimp icon), Trust List/Users (People icon), and Settings (Gear icon).

* **Transfer Tab Root (Receive Default + Send/Receive Switch)**: Opens directly on the **Receive Package** screen with a top segmented pill switch (`Send` / `Receive`, defaulting to `Receive`) and displays the local device identity badge.

* **Send Package Screen**:
* Features the top segmented switch (`Send` active, `Receive` inactive) and a "Create your package" header.
* Provides four media attachment buttons: `Photos`, `Camera`, `Files`, and `Text`.
* Displays "No files selected" inside the dark staging container when empty.
* Lists staged items with type icons, filenames, sizes, and an `X` button to remove individual files before dispatch.

* **Receive Package Screen**:
* Displays the top segmented switch (`Receive` active) and a central blimp radar (`PeerRadarView`) with nearby peer emoji avatars and "Waiting for your package..." while listening on the local socket.
* Transitions to "Package Received!" upon manifest arrival, rendering each file or pasted text snippet with an individual download icon button and a bottom "Download All" button.
* Transitions to "All Items Saved!" upon completion, displaying a blue `"Sender: <alias>"` label (`AirShipTheme.accentCyan`) beneath the title along with the saved items list.

* **Trust List & User Management Screen (Tab 2)**:
* Requires an authenticated Firebase session to add trusted peers or enable automatic downloads; unauthenticated users see a sign-in gate/prompt instead of trust-mutation controls.
* Includes a top search input with a `+` button that expands an inline secondary input drawer to query and add remote users by `USER_NAME_ID` (resolving public metadata via `peerDirectory/{userNameId}`).
* Renders each user row with an avatar icon/emoji, username, a heart icon toggle (solid heart = Trusted / Auto-Download enabled; outlined heart = Untrusted / Prompt required), and a trash icon to remove the user.

* **Settings Screen (Tab 3)**: Houses local device alias customization, destination folder permissions, and network interface status.

## 5. Client Architecture: Data Flow, Ports & Design Patterns

### End-to-End Unidirectional Data & Control Flow

```text
  UI View (SwiftUI / Compose)
     │  dispatches explicit Intent / Action
     ▼
  ViewModel (UDF State Holder)
     │  invokes Use Case or narrow Domain Port
     ▼
  Use Case (Application Orchestrator in CoreDomain)
     │  coordinates across Segregated Ports
     ▼
  Infrastructure Adapter (:core:bridge / :core:firebase / OS Adapter)
     │  offloads FFI / I/O & emits updates
     ▼
  Reactive Stream (AsyncStream<T> / StateFlow<T>)
     │  reduces into immutable UiState
     ▼
  UI View re-renders declaratively
```

### Segregated Domain Ports (ISP)

Instead of injecting a monolithic 30+ method `AirShipCoreBridge` into every ViewModel, `AirShipDomain` (`:core:domain`) defines **5 narrow Core Ports**, plus **Cloud Ports** and **Feature-Local Ports**:

1. **`LocalIdentityPort`**:
   * Reactive stream: `identityStream` (`AsyncStream<LocalDeviceIdentity>` / `StateFlow<LocalDeviceIdentity>`) — automatically propagates alias, emoji, device name, and identity resets to `Receive`, `TrustList`, and `Settings` without manual `refreshIdentity()` callback fan-out.
   * Commands: `currentIdentity()`, `updateAlias(_:)`, `updateAvatarEmoji(_:)`, `updateDeviceName(_:)`, `resetIdentity()`.
2. **`NetworkTransportPort`**:
   * Reactive stream: `networkStateStream` (`AsyncStream<NetworkInterfaceState>` / `StateFlow<NetworkInterfaceState>`).
   * Commands: `start()`, `stop()`, `restart()`, `refreshDiscovery()`, `handleAppForegrounded()`.
3. **`PeerDirectoryPort`**:
   * Reactive stream: `peersStream` (`AsyncStream<[Peer]>` / `StateFlow<List<Peer>>` unifying `isNearby`, `isSaved`, `isTrusted`, `isOwnAccountDevice`).
   * Commands: `listPeers()`, `addPeer(_:)`, `removePeer(id:)`, `setPeerTrust(id:isTrusted:)`, `revokeCloudTrustSession()`.
4. **`PackageSenderPort`**:
   * Commands: `sendPackage(to:items:onProgress:)`, `cancelOutgoingTransfer()`.
5. **`PackageReceiverPort`**:
   * Reactive stream: `incomingPackageEvents` (`AsyncStream<IncomingPackageEvent>` / `Flow<IncomingPackageEvent>`).
   * Commands: `downloadItems(packageId:itemIds:onProgress:)`, `finishPackage(packageId:)`, `rejectPackage(packageId:reason:)`.

* **Cloud Ports (`CoreDomain`)**: `AuthSessionProviding`, `AuthSessionValidating`, `AccountDocumentExistenceObserving`, `PasswordResetSending`, `EmailDomainValidating`, `AuthAuthenticating`, `UserProfilePort` (`UserAccountReading` & `UserAccountWriting`), `DeviceRegistrySyncing`, `PeerDirectoryLookingUp`, `OwnAccountDeviceProviding`, `AccountDeviceSessionManaging`, `TrustedContactsSyncing`, `TrustedContactsCoordinating`, `TrustedContactsAccountManaging`.
* **Feature-Local Ports & Adapters (`feature/<name>/port/` + `adapter/`)**: Pure protocols live in `port/` (e.g., `ClipboardWriting`, `ClipboardReading`, `HapticFeedbackPlaying`, `AttachmentStagingServiceProtocol`, `CameraAccessAuthorizing`, `PermissionStatusInspecting`, `SystemSettingsOpening`, `AppearancePreferencesReading`/`Writing`, `NetworkDiscoveryControlling`, `LocalIdentitySynchronizing`, `CloudTrustRevoking`), while concrete implementations live in `adapter/`.

Each feature injects **only** the narrow ports and Use Cases it requires:
* `SendViewModel` → `PeerDirectoryPort`, `PackageSenderPort`, `OwnAccountDeviceProviding`, `AttachmentStagingServiceProtocol`, `ClipboardReading`, `CameraAccessAuthorizing`
* `ReceiveViewModel` → `LocalIdentityPort`, `PeerDirectoryPort`, `PackageReceiverPort`, `NetworkTransportPort`, `EvaluateIncomingPackageUseCase`, `HapticFeedbackPlaying`
* `TrustListViewModel` → `LocalIdentityPort`, `PeerDirectoryPort`, `AuthSessionProviding`, `ResolveAndAddPeerUseCase`, `TrustedContactsCoordinating`, `ClipboardWriting`

### Process-Scoped Composition Root & Lifecycle

* **`AppContainer` (Manual Constructor DI)**:
  * **iOS**: `AirShipApp` owns a dedicated `AppContainer` instance that builds and wires `RustAirShipCoreFacade`, `CloudFirebase` adapters, Use Cases, and ViewModel factories outside `View` bodies.
  * **Android**: A custom `AirShipApplication` owns the single process-scoped `AppContainer`. `MainActivity` obtains ViewModels via a `ViewModelProvider.Factory` backed by `AppContainer`—**never** instantiate `RustAirShipCoreBridge`, coordinators, or `ViewModel`s inside `Activity.onCreate()`, so active TCP sockets, NSD sessions, and UI state survive configuration changes.
* **`AppLifecycleCoordinator`**:
  * Observes `scenePhase` on iOS and `ProcessLifecycleOwner` on Android to drive `NetworkTransportPort.start()`, `stop()`, and `handleAppForegrounded()` uniformly without Activity-local boolean flags.
* **Single Transfer Mode Owner**:
  * Hoist the active transfer mode (`Send` vs. `Receive`, defaulting to `Receive`) to a single parent owner (`AirShipApp` on iOS / `TransferShell` on Android) and pass `selectedMode` + `onSelectMode` down to `Send` and `Receive` views (forbid bidirectional `LaunchedEffect` ping-pong synchronization).

### Mandatory Design Patterns Catalog

| Pattern | Application in AirShip |
| --- | --- |
| **Hexagonal Architecture (Ports & Adapters)** | Every module strictly separates `model/`, pure `port/` interfaces (1 protocol per file), and concrete `adapter/` implementations: `CoreDomain` defines models, ports, in-memory adapters, coordinators, and Use Cases; `CoreBridge`, `CloudFirebase`, and feature `adapter/` packages implement those ports at the outer boundary. |
| **Interface Segregation (ISP)** | `RustAirShipCoreFacade` implements all 5 Core Ports, while consumers depend only on the individual port(s) they use. |
| **Facade + Collaborators** | `RustAirShipCoreFacade` stays thin (~150–250 lines) by delegating peer merging to `PeerDirectorySynchronizer`, transfers to `TransferSessionCoordinator`, and interface recovery to `NetworkInterfaceRecoveryWorker`. |
| **Use Case / Interactor** | Cross-feature workflows live in pure `CoreDomain` Use Cases—eliminating closure/callback chains (`onBeforeSignOut`, `onBeforeAccountDeletion`, `onLocalIdentityChanged`) in `AirShipApp` / `MainActivity`:<br>• `SignOutUseCase`: Unregister device → revoke local cloud trust → sign out.<br>• `DeleteAccountUseCase`: Re-authenticate → delete cloud contacts → delete all account devices → revoke local trust → delete Auth user.<br>• `UpdateUserProfileUseCase`: Save via `UserProfilePort` → update `LocalIdentityPort` (notifying observers via `identityStream`) → sync `DeviceRegistryPort`.<br>• `ResolveAndAddPeerUseCase`: Validate `USER_NAME_ID` → query `PeerDirectoryLookupPort` → reconcile metadata → persist locally & sync to cloud.<br>• `EvaluateIncomingPackageUseCase`: Combine `AuthSessionPort`, `OwnAccountDeviceProvider`, and Rust's `evaluate_sender_trust` to decide auto-download vs. manual prompt. |
| **Repository & Decorator** | `SessionAwareUserProfileRepository` (implemented symmetrically on **both** iOS and Android) decorates `LocalUserProfileStore` and `FirestoreUserAccountStore` behind `UserProfilePort`, routing reads/writes based on `AuthSessionPort`. |
| **Unidirectional Data Flow (UDF) + MVVM** | Each ViewModel exposes a single immutable `UiState` (or `@Published` read-only state) and mutates it solely in response to explicit intents or observed domain streams. |
| **Reactive State Propagation** | Cross-screen updates (`identityStream`, `peersStream`, `networkStateStream`, `authSessionStream`) flow reactively via streams instead of imperative cross-ViewModel refresh calls. |
| **Composition Root** | All concrete wiring happens once in `AppContainer`; service locators (`ServiceLocator.shared`) and global mutable singletons inside features are forbidden. |

### 1:1 Platform Idiom Mapping Reference

| Architectural Concept | iOS (Swift 6 + SwiftUI) | Android (Kotlin 2 + Compose) |
| --- | --- | --- |
| **Module Boundary** | SwiftPM targets in `src/ios/Package.swift` | Gradle subprojects in `src/android/settings.gradle.kts` |
| **Reactive State Stream** | `AsyncStream<T>` (ports) + `@Published` / `@Observable` (VMs) | `StateFlow<T>` / `Flow<T>` |
| **Error Contract** | Typed `throws(AirShipDomainError)` or `Result<T, AirShipDomainError>` | `DomainResult<T>` (`Success` / `Failure(AirShipDomainError)`) |
| **FFI Offloading** | Dedicated background `DispatchQueue` | Injected `CoroutineDispatcher` (`Dispatchers.IO`) |
| **Thread-Safe State** | Swift `actor` (prefer over `NSLock` + `@unchecked Sendable`) | Kotlin `Mutex` / `StateFlow.update` in `CoroutineScope` |
| **Composition Root** | `AppContainer` owned by `AirShipApp` | `AppContainer` owned by `AirShipApplication` + `ViewModelProvider.Factory` |
| **Lifecycle Hook** | `AppLifecycleCoordinator` observing `scenePhase` | `AppLifecycleCoordinator` observing `ProcessLifecycleOwner` |

## 6. Engineering Principles & Coding Standards

All code across Rust, Swift, and Kotlin must strictly enforce the following architectural rules:

**Lower-to-Higher Complexity Ordering (Bottom-Up Construction)**

* **File-Level Ordering**: Every source file must be ordered from lowest complexity to highest complexity: constants and primitive types first, pure helper functions second, domain structs/classes third, and complex orchestrators last.
* **Module-Level Ordering**: Build and import dependencies strictly upward from leaf primitives (`primitives` -> `domain` -> `crypto` / `storage` -> `network` -> `ffi` -> `CoreDomain` -> `CoreBridge` / `CloudFirebase` -> `Feature` -> `App`). Lower layers must never import higher layers.
* **FFI Concurrency & Generated Bindings Isolation**: Never block Swift's cooperative thread pool or Android's main thread with synchronous UniFFI socket/disk calls (`sendPackage`, `downloadIncomingItems`, `startListening`, `stopListening`, `finishIncomingPackage`, `rejectIncomingPackage`)—always dispatch them onto a dedicated background queue (`DispatchQueue` / `Dispatchers.IO`). Never hand-edit generated UniFFI bindings (`airship_ffi.swift` / `airship_ffi.kt`); isolate them in `AirShipCoreBindings` (`swiftLanguageMode(.v5)`) and `:core:bindings`.

**Modular & Decoupled Architecture (Ports & Adapters / Clean Layers)**

Keep every layer cleanly separated so business rules, UI, and external SDKs can evolve, test, and swap independently:

* **Domain Layer (Pure Models, Rules & Ports)**: Holds domain entities, value objects, state machines, validation helpers, Use Cases, and narrow port interfaces (`protocol` / `trait` / `interface`) in `src/core/domain` and `AirShipDomain` / `:core:domain`. Must have zero dependencies on UI frameworks (`SwiftUI`, `Compose`), cloud SDKs (`FirebaseAuth`, `FirebaseFirestore`), or OS persistence/networking APIs.
* **Application Layer (Use Cases, Coordinators & ViewModels)**: Coordinates workflows and UI state by depending *only* on domain models, Use Cases, and port abstractions injected via initializers. Application types must never instantiate concrete infrastructure adapters (`Firebase...`, `UserDefaults...`, `SharedPreferences...`, raw sockets) directly.
* **ViewModel & Domain Purity**: ViewModels must **never** import UI, media-picker, or cloud SDKs (`SwiftUI`, `PhotosUI`, `UIKit`, `Compose`, `ActivityResultContracts`, `FirebaseAuth`, `FirebaseFirestore`). Thin UI-layer adapters must convert OS picker/camera outputs (e.g., `PhotosPickerItem`, Android `Uri`) into pure domain `StagedAttachmentInput` models before calling ViewModel methods, and Views must map domain `AppearanceMode` to `ColorScheme` / Compose themes.
* **Infrastructure Layer (Adapters & External Integrations)**: Implements domain ports for specific technologies—Firebase Auth/Firestore services, `UserDefaults`/Keychain/`SharedPreferences` stores, mDNS/Bonjour/NSD discovery, socket transport, and `CoreBridge` adapters. Translate third-party SDK types and errors into domain models and `AirShipDomainError` at the adapter boundary so SDK types never leak upward.
* **Composition Root (`App` Entry Point)**: Centralize concrete dependency creation and wiring solely at the app boundary (`AppContainer` in `AirShipApp.swift` / `AirShipApplication`, and `src/core/ffi`).
* **Feature-Internal Layering & Cross-Feature Isolation**: Structure every feature into dedicated Hexagonal sub-folders (`model/`, `port/`, `adapter/`, `viewmodel/`, `ui/`)—keeping pure protocols in `port/`, concrete OS/bridge implementations in `adapter/`, and state models in `model/`—rather than mixing networking, persistence, and UI in one file. Features must never reach into another feature's internal state or services directly—coordinate cross-feature interactions via `CoreDomain` Use Cases and reactive streams wired at the composition root.
* **SDK & Vendor Isolation**: Always wrap external SDKs (Firebase, UniFFI, system permission/media frameworks) behind project-owned interfaces so offline mode, unit tests (`swift test`, `cargo test`, `testDebugUnitTest`), and future backend swaps require changing only the adapter.

**Function Granularity & Control Flow**

* **Small Function Bodies**: Functions and methods must not exceed 20 lines of executable code. Extract complex loops, parsing, or conditional branches into well-named private helper functions.
* **Single Level of Abstraction**: Every statement inside a function must operate at the same conceptual level. Do not mix low-level byte manipulation with high-level business workflow rules.
* **Cyclomatic Complexity & Guard Clauses**: Maximum cyclomatic complexity per function is 4. Use early returns (`guard let` in Swift, `?: return` in Kotlin, `?` operator in Rust) to eliminate nested `if/else` pyramids (max indentation depth: 2 levels).

**SOLID Principles**

* **Single Responsibility (SRP)**: Each class, struct, or Rust module must have exactly one reason to change (e.g., separate `MdnsAdvertiser` from `MdnsBrowser`, `PeerDirectorySynchronizer` from `TransferSessionCoordinator`, and `TrustEvaluator` from `FileStreamWriter`).
* **Open/Closed (OCP)**: Extend transfer media types (`Photos`, `Camera`, `Files`, `Text`) and discovery transports via traits/protocols/interfaces without modifying existing transfer engine pipelines.
* **Liskov Substitution (LSP)**: Mock discovery services, loop-back socket streams, and in-memory trust/auth/profile stores must be 100% substitutable for production implementations without altering caller behavior.
* **Interface Segregation (ISP)**: Split narrow consumer interfaces (`LocalIdentityPort`, `NetworkTransportPort`, `PeerDirectoryPort`, `PackageSenderPort`, `PackageReceiverPort`) rather than exposing monolithic manager interfaces.
* **Dependency Inversion (DIP)**: UI ViewModels, Use Cases, and high-level Rust orchestrators must depend exclusively on traits (`trait`, `protocol`, `interface`), injected via constructor initialization.

**Law of Demeter (Principle of Least Knowledge)**

* **No Train-Wreck Chaining**: Never chain more than one dot accessor across distinct object boundaries (forbid `peerManager.getSession().getSocket().getConfig().setPort()`).
* **Tell, Don't Ask**: Objects and structs must expose domain behavior methods (`peer.evaluateAutoDownloadPermission(for: manifest)`) rather than exposing internal mutable state for callers to inspect.

**Descriptive Naming & Immutability**

* **Intention-Revealing Identifiers**: Use full, unambiguous domain names (`trustedPeerFingerprints`, `pendingPackageManifest`, `incomingByteStream`). Single-letter variables (`x`, `p`, `d`) and vague terms (`data`, `manager`, `helper`, `info`, `util`) are strictly forbidden.
* **Immutability by Default**: Declare all variables immutable by default (`let` in Rust and Swift, `val` in Kotlin). State mutation must be isolated inside thread-safe actors (`actor` in Swift—preferred over `NSLock` + `@unchecked Sendable` boxes—`Mutex`/`RwLock` in Rust, and `Mutex` / `StateFlow.update` in Kotlin).

**Small Incremental Commits**: Each commit must implement a single feature, bug fix, or refactor. Avoid large monolithic commits that mix unrelated changes. If a feature with multiple sub-tasks is required, break it into a series of smaller commits with descriptive messages. All code changes and implementations are to be reviewed before committed.

## 7. Error Handling, Concurrency & Platform Mandates

**Zero Unhandled Crashes**

* **Rust (`src/core`)**: Ban `.unwrap()`, `.expect()`, and `panic!()` in all production paths. Every fallible function must return `Result<T, AirShipError>` mapped to a UniFFI error enum.
* **Swift (`src/ios`)**: Ban force-unwrapping (`!`), `try!`, and `as!`. Handle all FFI and port throws using structured `do/catch` blocks mapped to localized UI error states.
* **Kotlin (`src/android`)**: Ban the non-null assertion operator (`!!`). Wrap asynchronous operations in sealed domain/UI result states (`DomainResult.Failure`, `SendTransferStatus.Error`).

**Platform Permissions & OS Lifecycle Requirements**

* **iOS (`Info.plist` & Entitlements)**:
  * Configure `NSLocalNetworkUsageDescription` and `NSBonjourServices` (`_airship._tcp`) for local peer discovery. `BonjourPortAdvertiser` and `BonjourEndpointResolver` (`dnssd`) advertise/resolve Rust's bound TCP port without opening a second listening socket.
  * Configure `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription` for the Camera and Photos package builders.
  * Acquire `UIApplication.beginBackgroundTask` assertions (`BackgroundTransferAssertion`) around active Rust FFI transfers so iOS does not suspend sockets mid-download.

* **Android (`AndroidManifest.xml`, Lifecycle & Services)**:
  * Request `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, and `NEARBY_WIFI_DEVICES` (with `neverForLocation` flag on Android 13+).
  * Acquire and release `WifiManager.MulticastLock` strictly during active mDNS/NSD discovery sessions to preserve battery.
  * Own `AppContainer` in `AirShipApplication`, observe foreground/background transitions via `ProcessLifecycleOwner`, and create ViewModels through `ViewModelProvider.Factory` so active transfers and bridge state survive Activity recreation.
  * Run active file transfers inside a `ForegroundService` (`connectedDevice` / `dataSync` type) with persistent notification progress and write received files via `MediaStore` or Storage Access Framework (SAF). Keep `com.sun.jna.**` and `uniffi.**` in `proguard-rules.pro` for minified (`isMinifyEnabled = true`) release builds.

## 8. Testing & Verification Requirements

* **Mandatory TDD Development Flow (`Red → Implementation → Green → Validation`)**: All new features, bug fixes, Use Cases, ViewModels, and refactors must follow strict Test-Driven Development:
  1. **Red**: Write failing unit/contract tests first defining the expected behavior, state transitions, and edge cases (using narrow fake ports for ViewModels/Use Cases or loopback/in-memory streams for `src/core`), and run the test suite to confirm the failure.
  2. **Implementation**: Write the minimal, clean production code satisfying the architectural and complexity rules required to satisfy the failing test.
  3. **Green**: Re-run the targeted test suite to confirm all new and existing tests pass.
  4. **Refactor & Validation**: Refactor under green tests for clarity/DRY compliance, then run full platform formatting, lint/clippy, compilation, and integration checks before committing.
* **Core Unit & Integration Tests**: Every module in `src/core` requires unit tests covering both trusted (auto-accept) and untrusted (manual accept) state transitions using in-memory loopback streams before binding generation.
* **Domain Use Case & ViewModel Tests**: Pure Use Cases and ViewModels in `AirShipDomain` / `:core:domain` and `Feature*` / `:feature:*` must be tested by injecting narrow fake ports (e.g., `FakeLocalIdentityPort`, `FakePackageSenderPort`) without Firebase, UI hosts, or emulators. ViewModels must verify state transitions (`Empty -> Staged -> Sending -> Completed`, and `Waiting -> Package Received -> Downloading`).
* **Bridge Integration Tests**: `RustCoreBridgeIntegrationTests` (iOS) and `RustCoreBridgeTest` (Android) verify loopback transfers and FFI mapping through `RustAirShipCoreFacade` + Rust FFI.
* **Pre-Commit Verification**: Code agents must verify the following pass with zero warnings before completing any task:
  * Rust: `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings`, and `cargo test --workspace`.
  * iOS: Run `./scripts/build-ios-rust.sh` whenever `src/core` changes (or on a clean checkout, since `AirShipCoreFFI.xcframework` and `src/ios/CoreBridge/Generated` are gitignored), then run `swift test --package-path src/ios` and `xcodebuild build -project src/ios/AirShip.xcodeproj -scheme AirShip -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO` (using `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if `xcode-select` points to CommandLineTools).
  * Android: `./src/android/gradlew -p src/android testDebugUnitTest` (plus `./src/android/gradlew -p src/android assembleDebug`).

## 9. Firebase Authentication & Firestore Cloud Sync

AirShip uses **Firebase Authentication** (Email/Password) and **Cloud Firestore** to back user profiles, cloud-synced Trust Lists, and `USER_NAME_ID` directory lookup while keeping LAN P2P data transfers 100% offline.

**Authentication Gate & Offline Behavior**

* **Provider & App Config**: Email/Password sign-in is enabled in Firebase Auth (`FirebaseAuth`). On iOS, `FirebaseAppCheckConfigurator.configureAppCheckAndFirebase()` runs in `src/ios/AirShipApp.swift` with `GoogleService-Info.plist` and `FirebaseAppCheck` (Debug provider for development/Simulator, App Attest for release). On Android, `FirebaseAppBootstrap` configures Firebase with `google-services.json` and falls back cleanly to in-memory test/offline adapters when unconfigured.
* **Gated Capabilities**: Anonymous/signed-out users may still send and receive files over LAN with **manual approval required** on every incoming package. **Adding trusted peers, toggling trust (`isTrusted`), and authorizing automatic downloads are strictly locked behind an authenticated Firebase account.**
* **Sign-Out & Deletion**: Signing out revokes active cloud-synced trust/auto-download privileges locally and unregisters the current device from `users/{uid}/devices/{userNameId}` and `peerDirectory/{userNameId}` while preserving local `deviceName` and `identity.json`. Account deletion re-authenticates the user, revokes local trust, deletes all `users/{uid}/devices` and corresponding `peerDirectory/{userNameId}` entries before removing `users/{uid}`, and deletes the Firebase Auth user; email updates must follow Firebase's verification-before-update flow (`sendEmailVerification(beforeUpdatingEmail:)`).
* **Symmetric Clean Architecture Boundary**: Keep `AirShipDomain` (`:core:domain`) and all feature modules (`Feature*` / `:feature:*`) completely free of Firebase imports, depending only on `UserProfilePort`, `AuthSessionPort`, `AuthServicePort`, `DeviceRegistryPort`, `PeerDirectoryLookupPort`, `OwnAccountDeviceProvider`, and `TrustedContactsPort`. Implement concrete Firebase/Firestore adapters symmetrically in `AirShipCloudFirebase` (`src/ios/Firebase`) and `:core:firebase` (`src/android/firebase`)—including `FirestoreUserAccountStore` and `SessionAwareUserAccountStore` parity on Android—and inject them solely in `AppContainer`.

**Firestore Data Structure**

```text
firestore-root/
├── users/{uid}                              # Private account profile & preferences (authoritative username & avatarEmoji)
│   ├── devices/{userNameId}                 # User's registered devices & public fingerprints
│   └── trustedContacts/{peerIdentifier}     # Subcollection for Trust List peers
└── peerDirectory/{userNameId}               # Minimal public lookup index for "+" Add User
```

* **`users/{uid}` (Document — keyed by Firebase Auth `uid`)**:
  * `username` (`string`, 2–32 chars, mirrors `UserAccountProfile.username`)
  * `email` (`string`, normalized lowercase email)
  * `avatarEmoji` (`string`, single emoji character, default `"😊"` — single Firestore source of truth for the account's emoji)
  * `preferredAppearance` (`string`, optional `"system"` / `"light"` / `"dark"`)
  * `createdAt`, `updatedAt` (`timestamp`, `FieldValue.serverTimestamp()`)
* **`users/{uid}/trustedContacts/{peerIdentifier}` (Subcollection — 1:1 with `PeerBridgeModel`)**:
  * `peerIdentifier` (`string`, target `USER_NAME_ID`, matches document ID)
  * `displayAlias` (`string`)
  * `deviceName` (`string?`, optional physical device label cached for Trust List UI rendering)
  * `avatarEmoji` (`string`, cached for Trust List UI rendering)
  * `fingerprintHex` (`string`, 64-char SHA-256 hex of peer's Ed25519 public key)
  * `isTrusted` (`boolean`, `true` = solid heart / auto-download enabled, `false` = outlined heart / prompt required)
  * `linkedUid` (`string?`, optional owner `uid` resolved from `peerDirectory`)
  * `addedAt`, `updatedAt` (`timestamp`)
* **`users/{uid}/devices/{userNameId}` (Subcollection — per-device cryptographic identity)**:
  * `userNameId` (`string`, e.g. `"USER_A1B2C3D4"`, matches document ID)
  * `deviceName` (`string`, physical device label broadcast over mDNS/Bonjour `dev`, e.g. `"Felix's iPhone 18 Pro Max"`)
  * `displayAlias` (`string`, account username / device alias broadcast over mDNS/Bonjour `alias`)
  * `fingerprintHex` (`string`, 64-char SHA-256 hex)
  * `publicKeyBase64` (`string`, Ed25519 public key only)
  * `platform` (`string`, `"ios"` or `"android"`)
  * `updatedAt` (`timestamp`, `FieldValue.serverTimestamp()`)
  * *(Does not store `avatarEmoji`; `users/{uid}.avatarEmoji` is authoritative.)*
* **`peerDirectory/{userNameId}` (Top-level exact-ID lookup index)**:
  * `ownerUid` (`string`, Firebase Auth `uid` of the device owner)
  * `userNameId` (`string`, matches document ID)
  * `avatarEmoji` (`string`, single emoji character, mirrors `users/{ownerUid}.avatarEmoji` for public discovery)
  * `displayAlias` (`string`)
  * `deviceName` (`string`, physical device label)
  * `fingerprintHex` (`string`)
  * `updatedAt` (`timestamp`, `FieldValue.serverTimestamp()`)

**Security Rules & Data Exclusion Mandates**

* **Deployed Firestore Rules Contract (`firestore.rules`)**:
  * `users/{uid}` and its `trustedContacts` and `devices` subcollections allow `read, write` only when `request.auth != null && request.auth.uid == uid`.
  * `peerDirectory/{userNameId}` allows `get` for signed-in users (`request.auth != null`), explicitly denies `list` (`allow list: if false;` to prevent user enumeration/scraping), allows `create, update` only when `request.resource.data.ownerUid == request.auth.uid`, and allows `delete` only when `resource.data.ownerUid == request.auth.uid`.
* **Never Store in Firestore**:
  * Ed25519 **private keys** (must remain local on-device).
  * Ephemeral LAN IP addresses or socket ports (discovered dynamically via mDNS / UDP port 53317).
  * Transferred file bytes or pasted text payloads (always streamed directly P2P over LAN).
