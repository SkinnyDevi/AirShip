# AirShip iOS Architecture Migration & Implementation Plan

> **Scope:** Target multi-target Clean Architecture for `src/ios`, aligned 1:1 with `src/android` (`ANDROID_ARCHITECTURE_PLAN.md`) and governed by [AGENTS.md](../AGENTS.md).

---

## 1. Executive Summary & Current Gaps

The iOS client already ships the full feature set (Home, Send, Receive, Trust List, Settings, Firebase Auth/Firestore sync, and `RustAirShipCoreBridge`), but all Swift code currently lives inside a single SwiftPM library target and exhibits several coupling bottlenecks:

1. **Single Monolithic SwiftPM Target**: [Package.swift](../src/ios/Package.swift#L30-L55) compiles `Localization`, `CoreBridge`, `Components`, and `Features` together into one `AirShipKit` target (only `AirShipCoreBindings` and `AirShipCoreFFI` are separate). There is no compiler boundary preventing features from importing sibling features, UI frameworks inside ViewModels, or concrete `CoreBridge` internals.
2. **Monolithic Bridge Protocol (ISP Violation)**: [AirShipCoreBridgeProtocol.swift](../src/ios/CoreBridge/Protocols/AirShipCoreBridgeProtocol.swift) bundles ~30 methods across identity, discovery, peer trust, sending, and receiving. `HomeViewModel` receives the entire protocol despite only needing local identity, and test fakes must stub dozens of unrelated methods.
3. **937-Line `RustAirShipCoreBridge.swift`**: [RustAirShipCoreBridge.swift](../src/ios/CoreBridge/RustCore/RustAirShipCoreBridge.swift) combines FFI queue dispatching, peer merging, placeholder-fingerprint reconciliation, Bonjour discovery coordination, and transfer session tracking in one file—and relies on `NSLock` + `@unchecked Sendable` wrapper boxes (such as `SynchronizedNetworkStateBox`) instead of Swift `actor`s.
4. **Inline Composition & Closure Chains in `AirShipApp.swift`**: [AirShipApp.swift](../src/ios/AirShipApp.swift#L20-L108) constructs every adapter, coordinator, and `@StateObject` inside `AirShipApp.init()`, wiring cross-feature side effects through closure chains (`onBeforeSignOut`, `onBeforeAccountDeletion`, `onDeviceSyncNeeded`, `onLocalIdentityChanged`) and [SettingsCoordinatorRelay](../src/ios/Features/Settings/SettingsViewModel.swift#L56-L65).
5. **UI & Media SDK Leaks in ViewModels**:
   - [SendViewModel.swift](../src/ios/Features/Send/SendViewModel.swift#L3-L4) imports `PhotosUI` and `SwiftUI` directly (`importPhotosPickerItems(_ pickerItems: [PhotosPickerItem])`).
   - [SettingsViewModel.swift](../src/ios/Features/Settings/SettingsViewModel.swift#L3) imports `SwiftUI` solely to expose `preferredColorScheme: ColorScheme?`.
6. **Domain Rules Duplicated in ViewModels**:
   - [ReceiveViewModel.swift](../src/ios/Features/Receive/ReceiveViewModel.swift#L57-L71) (446 lines) re-implements `isPeerMatchingOffer` / `isTrustedSender` locally alongside auth/account/own-device coordination.
   - [TrustListViewModel.swift](../src/ios/Features/TrustList/TrustListViewModel.swift) (525 lines) embeds directory metadata reconciliation, search/filtering, and confirmation state.
7. **Legacy `Native/` Code Compiled in Production Target**: `src/ios/CoreBridge/Native/*` (`NativeAirShipCoreBridge.swift`, `FramedNetworkChannel.swift`, `PackageTransferClient.swift`, etc.) is still compiled inside `AirShipKit`.

---

## 2. Target SwiftPM Multi-Target Topology

### `src/ios/Package.swift` Targets

1. `AirShipCoreFFI` (`.binaryTarget` -> `Frameworks/AirShipCoreFFI.xcframework`)
2. `AirShipCoreBindings` (`CoreBridge/Generated/airship_ffi.swift`, `.swiftLanguageMode(.v5)`)
3. `AirShipDomain` (Pure Swift 6 domain models, errors, 5 Core Ports, Cloud Ports, Use Cases, `SessionAwareUserProfileRepository`)
4. `AirShipDesignSystem` (`Components/` + `AirShipTheme` + `Localization/`)
5. `AirShipCoreBridge` (`CoreBridge/RustCore/` + `CoreBridge/Platform/` implementing the 5 Core Ports)
6. `AirShipCloudFirebase` (`Firebase/` implementing the Cloud Ports)
7. `FeatureTransfer` (`Home`, `Send`, `Receive`)
8. `FeatureTrustList` (`TrustList`)
9. `FeatureAuth` (`Auth`)
10. `FeatureSettings` (`Settings`)
11. `AirShipApp` (Xcode app target: `AirShipApp.swift`, `AppContainer.swift`, `AppLifecycleCoordinator.swift`)

### Target Dependency Matrix (Compiler-Enforced)

| Target | Allowed Target Dependencies | Forbidden Imports |
| --- | --- | --- |
| `AirShipCoreBindings` | `AirShipCoreFFI` | `SwiftUI`, `Firebase*`, `AirShipDomain`, Features |
| `AirShipDomain` | None (Foundation only) | `SwiftUI`, `UIKit`, `PhotosUI`, `Network`, `Firebase*` |
| `AirShipDesignSystem` | `SwiftUI` | `AirShipCoreBridge`, `AirShipCloudFirebase`, Features |
| `AirShipCoreBridge` | `AirShipDomain`, `AirShipCoreBindings`, `AirShipCoreFFI` | `SwiftUI`, `Firebase*`, Features |
| `AirShipCloudFirebase` | `AirShipDomain`, `FirebaseAuth`, `FirebaseFirestore`, `FirebaseAppCheck` | `SwiftUI`, `AirShipCoreBridge`, Features |
| `FeatureTransfer` | `AirShipDomain`, `AirShipDesignSystem` | `AirShipCoreBridge`, `AirShipCloudFirebase`, sibling features |
| `FeatureTrustList` | `AirShipDomain`, `AirShipDesignSystem` | `AirShipCoreBridge`, `AirShipCloudFirebase`, sibling features |
| `FeatureAuth` | `AirShipDomain`, `AirShipDesignSystem` | `AirShipCoreBridge`, `AirShipCloudFirebase`, sibling features |
| `FeatureSettings` | `AirShipDomain`, `AirShipDesignSystem` | `AirShipCoreBridge`, `AirShipCloudFirebase`, sibling features |
| `AirShipApp` | All modules (Composition Root only) | Business logic inside SwiftUI `View`s |

### Target Folder Distribution (`src/ios/`)

```text
src/ios/
├── Frameworks/AirShipCoreFFI.xcframework
├── Sources/
│   ├── AirShipDomain/
│   │   ├── Model/                     # LocalDeviceIdentity, Peer, Manifest, AirShipDomainError
│   │   ├── Port/                      # 5 Core Ports + Cloud Ports
│   │   ├── UseCase/                   # SignOutUseCase, DeleteAccountUseCase, UpdateUserProfileUseCase,
│   │   │                              # ResolveAndAddPeerUseCase, EvaluateIncomingPackageUseCase
│   │   └── Repository/                # SessionAwareUserProfileRepository (Decorator)
│   ├── AirShipDesignSystem/           # AirShipTheme, AirShipSymbol, BlimpLogoView, FloatingBottomBar,
│   │                                  # PeerRadarView, SegmentedToggleView, AirShipLocalization
│   ├── AirShipCoreBridge/
│   │   ├── Generated/                 # AirShipCoreBindings (airship_ffi.swift, Swift 5 mode)
│   │   ├── RustCore/                  # RustCoreControllerAdapter, RustCoreMapping, RustCoreCallbacks,
│   │   │                              # PeerDirectorySynchronizer, TransferSessionCoordinator, RustAirShipCoreFacade
│   │   └── Platform/                  # BonjourPortAdvertiser, BonjourPeerBrowser, BonjourEndpointResolver,
│   │                                  # BackgroundTransferAssertion, NetworkInterfaceRecoveryWorker,
│   │                                  # TcpTransportParameters, AppleDeviceModelResolver
│   ├── AirShipCloudFirebase/          # FirebaseAppCheckConfigurator, FirebaseAuthAdapter, FirestoreUserAccountStore,
│   │                                  # FirestoreDeviceRegistry, FirestoreTrustedContactsStore
│   └── Features/
│       ├── Transfer/                  # Model/, Port/ (AttachmentStagingPort, HapticFeedbackPort),
│       │                              # ViewModel/ (Home, Send, Receive), UI/ (Views + PhotosPickerAdapter)
│       ├── TrustList/                 # Model/, Port/ (ClipboardPort), ViewModel/, UI/
│       ├── Auth/                      # Model/, Port/ (EmailDomainValidatorPort), ViewModel/, UI/
│       └── Settings/                  # Model/, Port/ (PermissionInspectorPort, AppearancePreferencesPort),
│                                      # ViewModel/ (Settings, UserSettings, Permissions, LocalNetworkDiscovery, Appearance),
│                                      # UI/
└── App/
    ├── AirShipApp.swift               # Root Scene + TabView + Auth sheet presentation
    ├── AppContainer.swift             # Manual constructor DI wiring all adapters, ports & Use Cases
    └── AppLifecycleCoordinator.swift  # scenePhase -> NetworkTransportPort
```

---

## 3. Incremental Migration Plan (6 Phases)

Every phase and task below must follow the **TDD workflow (`Red → Implementation → Green → Refactor & Validation`)**: write failing Swift Testing / XCTest cases against narrow fake ports or domain contracts first (**Red**), implement the minimal change to satisfy them (**Green**), refactor cleanly under passing tests, and run full validation (`swift test --package-path src/ios`, `xcodebuild build`, and `./scripts/build-ios-rust.sh` + `cargo test --workspace` if `src/core` changed) before committing.

### Phase 1 — Segregate `AirShipCoreBridgeProtocol` into 5 Domain Ports (Non-Breaking)
- **Objective**: Replace the 30-method protocol with narrow, consumer-focused ports.
- **Steps**:
  1. Define the 5 Core Ports in `AirShipDomain` (initially inside `AirShipKit` before splitting targets):
     - `LocalIdentityPort`: `identityStream: AsyncStream<LocalDeviceIdentity>`, `currentIdentity()`, `updateAlias(_:)`, `updateAvatarEmoji(_:)`, `updateDeviceName(_:)`, `resetIdentity()`.
     - `NetworkTransportPort`: `networkStateStream: AsyncStream<NetworkInterfaceState>`, `start()`, `stop()`, `restart()`, `refreshDiscovery()`, `handleAppForegrounded()`.
     - `PeerDirectoryPort`: `peersStream: AsyncStream<[Peer]>`, `listPeers()`, `addPeer(_:)`, `removePeer(id:)`, `setPeerTrust(id:isTrusted:)`, `revokeCloudTrustSession()`.
     - `PackageSenderPort`: `sendPackage(to:items:onProgress:)`, `cancelOutgoingTransfer()`.
     - `PackageReceiverPort`: `incomingPackageEvents: AsyncStream<IncomingPackageEvent>`, `downloadItems(packageId:itemIds:onProgress:)`, `finishPackage(packageId:)`, `rejectPackage(packageId:reason:)`.
  2. Define typed `AirShipDomainError` (`Error & Sendable & Equatable`).
  3. Update `HomeViewModel`, `SendViewModel`, `ReceiveViewModel`, `TrustListViewModel`, and Settings ViewModels to accept only the specific port(s) they require.
- **Done Criteria**: No ViewModel depends on `AirShipCoreBridgeProtocol`; test doubles only implement the narrow port(s) under test.

### Phase 2 — Decompose `RustAirShipCoreBridge.swift` & Quarantine `Native/`
- **Objective**: Bring `CoreBridge/RustCore` from 937 lines down to symmetric collaborator classes matching Android.
- **Steps**:
  1. Extract `PeerDirectorySynchronizer` (Bonjour browser + Rust stored peer merge + metadata refresh) and `TransferSessionCoordinator` (send/receive lifecycle + `BackgroundTransferAssertion`) out of `RustAirShipCoreBridge.swift`.
  2. Rename or wrap the thin composition (~150–250 lines) as `RustAirShipCoreFacade`, implementing the 5 Core Ports and publishing identity updates over `identityStream`.
  3. Replace `NSLock` + `@unchecked Sendable` boxes (`SynchronizedNetworkStateBox`, `InterfaceStateSnapshotBox`, etc.) with Swift `actor`s wherever state can be accessed asynchronously.
  4. Exclude `CoreBridge/Native/*` from `AirShipCoreBridge` (remove or move to an archival/legacy-only test target so it never ships in the app).
- **Done Criteria**: `RustAirShipCoreBridge.swift` is replaced by focused collaborators; `RustCoreBridgeIntegrationTests` passes with zero Swift 6 concurrency warnings.

### Phase 3 — Extract `AppContainer`, `AppLifecycleCoordinator` & Pure Use Cases
- **Objective**: Eliminate closure chains (`onBeforeSignOut`, `onBeforeAccountDeletion`, `onDeviceSyncNeeded`, `onLocalIdentityChanged`) and `SettingsCoordinatorRelay`.
- **Steps**:
  1. Introduce `AppContainer` (owned by `AirShipApp`) to instantiate `RustAirShipCoreFacade`, `AirShipCloudFirebase` adapters, Use Cases, and ViewModels outside `View` bodies.
  2. Introduce `AppLifecycleCoordinator` to translate `scenePhase` changes into `NetworkTransportPort.start()`, `stop()`, and `handleAppForegrounded()`.
  3. Extract pure `AirShipDomain` Use Cases:
     - `SignOutUseCase` (unregister device -> `PeerDirectoryPort.revokeCloudTrustSession()` -> sign out)
     - `DeleteAccountUseCase` (re-auth -> delete cloud contacts -> delete account devices -> revoke local trust -> delete Auth user)
     - `UpdateUserProfileUseCase` (save via `UserProfilePort` -> update `LocalIdentityPort` -> sync `DeviceRegistryPort`)
     - `ResolveAndAddPeerUseCase` (validate `USER_NAME_ID` -> lookup `PeerDirectoryLookupPort` -> reconcile metadata -> persist locally & sync cloud)
     - `EvaluateIncomingPackageUseCase` (combine `AuthSessionPort`, `OwnAccountDeviceProvider`, and Rust `evaluate_sender_trust`)
  4. Remove `SettingsCoordinatorRelay` and imperative `refreshIdentity()` callbacks; `HomeViewModel`, `ReceiveViewModel`, and `TrustListViewModel` observe `LocalIdentityPort.identityStream`.
- **Done Criteria**: `AirShipApp.swift` only renders the scene and forwards `scenePhase`; cross-feature workflows are tested directly at the Use Case layer.

### Phase 4 — Enforce ViewModel Purity & Feature Symmetry
- **Objective**: Strip UI/media frameworks from ViewModels and unify the 4-folder feature layout.
- **Steps**:
  1. Remove `import PhotosUI` and `import SwiftUI` from `SendViewModel.swift`: introduce a UI-layer `PhotosPickerAdapter` in `Features/Transfer/UI/` that loads `PhotosPickerItem` bytes/URLs into pure domain `StagedAttachmentInput` values before passing them to `SendViewModel`.
  2. Remove `import SwiftUI` from `SettingsViewModel.swift`: keep `selectedAppearanceMode: AppearanceMode` in the ViewModel and map `AppearanceMode` -> `ColorScheme?` inside `AirShipApp` / Views.
  3. Remove local `isTrustedSender` / `isPeerMatchingOffer` from `ReceiveViewModel.swift`, delegating trust evaluation to `EvaluateIncomingPackageUseCase` (backed by `src/core/domain`).
  4. Reorganize `Features/Transfer` (`Home`, `Send`, `Receive`), `Features/TrustList`, `Features/Auth`, and `Features/Settings` into `Model/`, `Port/`, `ViewModel/`, `UI/` mirroring Android 1:1.
- **Done Criteria**: Zero `SwiftUI`, `UIKit`, or `PhotosUI` imports exist in any `*ViewModel.swift` or `AirShipDomain` file.

### Phase 5 — Isolate `AirShipCloudFirebase` Behind Domain Ports
- **Objective**: Give Firebase adapters a strict module boundary matching Android's `:core:firebase`.
- **Steps**:
  1. Move `src/ios/Firebase/*` into the dedicated `AirShipCloudFirebase` target depending only on `AirShipDomain` and Firebase SDKs.
  2. Ensure `SessionAwareUserAccountStore` (renamed/aligned as `SessionAwareUserProfileRepository` in `AirShipDomain`) composes `LocalUserProfileStore` and `FirestoreUserAccountStore` behind `UserProfilePort`, with zero Firebase types leaking out of `AirShipCloudFirebase`.
- **Done Criteria**: `AirShipDomain` and all `Feature*` targets compile and pass `swift test` with zero Firebase imports.

### Phase 6 — Split `Package.swift` into Multi-Target Graph & Update Tests
- **Objective**: Lock down architectural boundaries in Swift 6 at compile time.
- **Steps**:
  1. Update `src/ios/Package.swift` to declare `AirShipDomain`, `AirShipDesignSystem`, `AirShipCoreBridge`, `AirShipCloudFirebase`, `FeatureTransfer`, `FeatureTrustList`, `FeatureAuth`, and `FeatureSettings` (preserving `.swiftLanguageMode(.v5)` exclusively on `AirShipCoreBindings`).
  2. Update `AirShip.xcodeproj` target dependencies to link the split targets and `AirShipApp`.
  3. Organize `src/ios/Tests/` by module/feature (`DomainTests`, `CoreBridgeTests`, `TransferFeatureTests`, `TrustListFeatureTests`, `SettingsFeatureTests`, `AuthFeatureTests`) injecting narrow fake ports.
- **Done Criteria**: Importing `AirShipCoreBridge` or `FirebaseAuth` inside any `Feature*` target or importing `SwiftUI` inside `AirShipDomain` fails `swift build`.

---

## 4. Swift 6 / iOS Design Patterns & Coding Conventions Checklist

- **Mandatory TDD Development Flow (`Red → Implementation → Green → Refactor & Validation`)**:
  - **Red**: Write failing Swift Testing / XCTest cases first (testing pure `AirShipDomain` Use Cases and `@MainActor` ViewModels with narrow fake ports such as `FakeLocalIdentityPort` or `FakePackageSenderPort`) and confirm failure.
  - **Implementation → Green**: Write the minimal Swift 6 production code to make the tests pass while preserving strict concurrency and target boundaries.
  - **Refactor & Validation**: Refactor under green tests and validate the full suite (`swift test --package-path src/ios`, `xcodebuild build`, and `./scripts/build-ios-rust.sh` + `cargo test --workspace` when `src/core` changes).
- **Swift 6 Strict Concurrency**:
  - Mark ViewModels `@MainActor` with `@Published public private(set) var` state (or `@Observable`) mutated solely via explicit intent methods or observed `AsyncStream` tasks.
  - Prefer Swift `actor`s for thread-safe mutable state over `NSLock` + `@unchecked Sendable` boxes.
  - Dispatch all blocking UniFFI FFI calls (`sendPackage`, `downloadIncomingItems`, `startListening`, `stopListening`, `finishIncomingPackage`, `rejectIncomingPackage`) onto a dedicated background `DispatchQueue`—never block Swift's cooperative thread pool.
- **Zero Unhandled Crashes**:
  - **Ban `!`, `try!`, and `as!`** in all production paths. Use `do/catch` mapped to `AirShipDomainError` and localized UI error states.
- **Function Granularity & Complexity**:
  - Bottom-up file ordering: constants/primitives -> pure helper functions -> domain/state structs -> orchestrators/ViewModels.
  - Max **20 lines** of executable code per function, max cyclomatic complexity **4**, max indentation depth **2** (use `guard ... else { return }`).
  - Single level of abstraction per function; enforce Law of Demeter (no multi-hop dot chaining).
- **Platform Mandates**:
  - Never hand-edit `CoreBridge/Generated/airship_ffi.swift`; regenerate via `./scripts/build-ios-rust.sh` whenever `src/core` changes.
  - Maintain `NSLocalNetworkUsageDescription`, `NSBonjourServices` (`_airship._tcp`), `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, and `BackgroundTransferAssertion` (`UIApplication.beginBackgroundTask`) around active transfers.
  - Follow small, incremental commits per sub-task.

---

## 5. Verification Commands

Run after every phase (run `./scripts/build-ios-rust.sh` first whenever `src/core` changes or on a clean checkout):

```bash
# 1. Rust Core (if src/core was modified)
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# 2. Rebuild XCFramework + UniFFI Swift Bindings (when src/core changes)
./scripts/build-ios-rust.sh

# 3. SwiftPM Unit & Integration Tests
swift test --package-path src/ios

# 4. Full Xcode iOS App Build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild build \
  -project src/ios/AirShip.xcodeproj \
  -scheme AirShip \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO
```
