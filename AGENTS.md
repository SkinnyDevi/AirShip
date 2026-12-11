## 1. Project Overview & Core Language Selection

AirShip is a native cross-platform peer-to-peer (P2P) local file and text sharing application for iOS and Android with a cryptographic trust-list permission layer.

* **Core Engine (src/core — Rust + UniFFI)**: Handles Ed25519 identity keys, atomic JSON persistence, trust evaluation, canonical `0x01`–`0x09` framed TCP streaming, and chunked file I/O without garbage-collection pauses (mTLS 1.3 and UDP fallback discovery are planned extensions on top of the active TCP transport).
* **iOS Client (src/ios — Swift 6 + SwiftUI)**: Implements native iOS UI, platform permissions, Bonjour discovery (`Network`/`dnssd`), background task assertions, and lifecycle hooks consuming `AirShipCoreFFI.xcframework` via `RustAirShipCoreBridge`.
* **Android Client (src/android — Kotlin 2 + Jetpack Compose)**: Implements Material 3 / custom Compose UI, `NsdManager` discovery, `MulticastLock`, foreground transfer services, and scoped storage APIs (currently using a Kotlin socket bridge pending Rust JNI/UniFFI integration).

| Layer | Technology | Responsibility | Binding Mechanism |
| --- | --- | --- | --- |
| Shared Core | Rust (2024 Edition) | Identity, Storage, Trust Engine, Framed TCP I/O | UniFFI Procedural Macros (`0.28`) |
| iOS Native | Swift 6, SwiftUI | UI Rendering, Bonjour (`dnssd`), File Picker, Lifecycle | `AirShipCoreFFI.xcframework` + `AirShipCoreBindings` |
| Android Native | Kotlin 2, Compose | UI Rendering, `NsdManager`, `MulticastLock`, Scoped Storage | JNI + JNA AAR Artifact (Planned) |

Rust outperforms Kotlin Multiplatform (KMP) and C++ for AirShip because P2P file transfer requires identical low-level TCP/QUIC socket behavior, raw multicast UDP packet handling, and zero-copy byte streaming across both OS kernels.

## 2. Repository Directory Structure

All agent-generated code must strictly follow this three-folder root architecture under **src**:

* **src/core**: Rust workspace containing domain logic, networking, persistence, and FFI definitions.
* **src/core/primitives**: Byte buffers, SHA-256 byte/file hashing, cryptographic hash wrappers, peer IDs, and error types.
* **src/core/domain**: Peer entities, trust-list models, package manifests, and trust evaluation rules.
* **src/core/crypto**: Ed25519 keypair generation (`Ed25519IdentityGenerator`), persistent `FileDeviceIdentityStore` (`identity.json`), and certificate pin models.
* **src/core/network**: Canonical `0x01`–`0x09` JSON wire codec, `TcpTransferClient`, and `TcpPackageReceiver` (binding TCP and returning the assigned port to OS-native discovery; mTLS 1.3 and UDP fallback beacons planned).
* **src/core/storage**: Atomic file-backed persistence (`FileStorageEngine` for `peers.json` and `transfer_logs.json`) and in-memory test stores.
* **src/core/ffi**: Thin UniFFI (`0.28`) boundary (`AirShipCoreController`, callback interfaces, and optional `bindgen-cli` binary) exposing thread-safe operations to Swift and Kotlin.

* **src/ios**: Native Xcode project following MVVM + Clean Architecture (Domain/Ports in `Models` & `Protocols`, Infrastructure adapters in `Services` & `CoreBridge`, Presentation in `ViewModels` & `Views`, wired at the `AirShipApp.swift` composition root using `RustAirShipCoreBridge`).
* **src/ios/CoreBridge**: Split into Clean Architecture sub-layers:
  * `Models/` & `Protocols/`: Shared bridge models (`LocalDeviceIdentity`, `TransferProtocolConstants`, `PeerBridgeModel`) and `AirShipCoreBridgeProtocol`.
  * `Platform/`: OS-only Apple adapters (`BonjourPortAdvertiser`, `BonjourPeerBrowser`, `BonjourEndpointResolver`, `BackgroundTransferAssertion`, `NetworkInterfaceRecoveryWorker`, `TcpTransportParameters`).
  * `RustCore/`: Production Rust-backed `RustAirShipCoreBridge`, `RustCoreControllerAdapter`, `RustCoreMapping`, and `RustCoreCallbacks`.
  * `Generated/`: Gitignored `uniffi-bindgen` Swift output (`airship_ffi.swift`), built by `scripts/build-ios-rust.sh` alongside gitignored `src/ios/Frameworks/AirShipCoreFFI.xcframework` and compiled in its own `AirShipCoreBindings` target (`Package.swift`, `.swiftLanguageMode(.v5)`).
  * `Mock/`: `MockCoreBridge` for fast ViewModel tests.
  * `Native/`: Preserved legacy Swift-only networking/codec implementation, decoupled from `RustCore`, `Platform`, and `Features`.
* **src/ios/Components**: Reusable UI primitives including the blimp logo, segmented toggles, and floating bottom bar.
* **src/ios/Features/Auth**: Authentication session models, protocols (`AuthSessionProviding`), and providers.
* **src/ios/Features/Home**: Identity display screen showing the local user ID and primary mode switcher.
* **src/ios/Features/Send**: Package builder supporting Photos, Camera, Files, and Text inputs.
* **src/ios/Features/Receive**: Listener view handling waiting states and incoming package queues.
* **src/ios/Features/TrustList**: Peer search, manual user addition, heart trust toggles, and peer deletion.
* **src/ios/Features/Settings**: Modular feature layout (`Models`, `Protocols`, `Services`, `ViewModels`, `Views`) for account/cloud auth, device alias configuration, permissions, appearance, and network diagnostics.

* **src/android**: Native Android Studio project following MVVM + Unidirectional Data Flow (UDF).
* **src/android/corebridge**: Generated UniFFI Kotlin bindings wrapped in Kotlin Coroutines and `Flow<T>`.
* **src/android/designsystem**: Reusable Compose components matching the wireframes.
* **src/android/features/home**: Identity screen and Send/Receive navigation entry point.
* **src/android/features/send**: Multi-source attachment staging list with item removal controls.
* **src/android/features/receive**: Active listening screen with individual and batch download controls.
* **src/android/features/trustlist**: Searchable contact list with inline user addition and trust toggles.
* **src/android/features/settings**: System preferences, background execution toggles, and network diagnostics.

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

* **Global Bottom Navigation Bar**: A persistent floating pill at the bottom of all screens containing three tabs: Transfer/Home (Blimp icon), Trust List/Users (People icon), and Settings (Gear icon).

* **Identity Home Screen (Tab 1 Root)**: Displays the central AirShip blimp illustration, the user's current `USER_NAME_ID`, and a segmented pill button to enter `Send` or `Receive` mode.

* **Send Package Screen**:
* Features a top segmented switch (`Send` active, `Receive` inactive) and a "Create your package" header.
* Provides four media attachment buttons: `Photos`, `Camera`, `Files`, and `Text`.
* Displays "No files selected" inside the dark staging container when empty.
* Lists staged items with type icons, filenames, sizes, and an `X` button to remove individual files before dispatch.

* **Receive Package Screen**:
* Displays a top segmented switch (`Receive` active) and a central blimp icon with "Waiting for your package..." while listening on the local socket.
* Transitions to "Package Received!" upon manifest arrival, rendering each file or pasted text snippet with an individual download icon button and a bottom "Download All" button.

* **Trust List & User Management Screen (Tab 2)**:
* Requires an authenticated Firebase session to add trusted peers or enable automatic downloads; unauthenticated users see a sign-in gate/prompt instead of trust-mutation controls.
* Includes a top search input with a `+` button that expands an inline secondary input drawer to query and add remote users by `USER_NAME_ID` (resolving public metadata via `peerDirectory/{userNameId}`).
* Renders each user row with an avatar icon/emoji, username, a heart icon toggle (solid heart = Trusted / Auto-Download enabled; outlined heart = Untrusted / Prompt required), and a trash icon to remove the user.

* **Settings Screen (Tab 3)**: Houses local device alias customization, destination folder permissions, and network interface status.

## 5. Engineering Principles & Coding Standards

All code across Rust, Swift, and Kotlin must strictly enforce the following architectural rules:

**Lower-to-Higher Complexity Ordering (Bottom-Up Construction)**

* **File-Level Ordering**: Every source file must be ordered from lowest complexity to highest complexity: constants and primitive types first, pure helper functions second, domain structs/classes third, and complex orchestrators last.
* **Module-Level Ordering**: Build and import dependencies strictly upward from leaf primitives (`primitives` -> `domain` -> `crypto` / `storage` -> `network` -> `ffi` -> `CoreBridge` -> `ViewModel` -> `View`). Lower layers must never import higher layers.
* **FFI Concurrency & Generated Bindings Isolation**: Never block Swift's cooperative thread pool or Android's main thread with synchronous UniFFI socket/disk calls (`sendPackage`, `downloadIncomingItems`, `startListening`, `stopListening`, `finishIncomingPackage`, `rejectIncomingPackage`)—always dispatch them onto a dedicated background queue (`DispatchQueue` / `Dispatchers.IO`). Never hand-edit generated UniFFI bindings (`CoreBridge/Generated/airship_ffi.swift`); isolate them in `AirShipCoreBindings` (`swiftLanguageMode(.v5)`).

**Modular & Decoupled Architecture (Ports & Adapters / Clean Layers)**

Keep every layer cleanly separated so business rules, UI, and external SDKs can evolve, test, and swap independently:

* **Domain Layer (Pure Models, Rules & Ports)**: Holds domain entities, value objects, state machines, validation helpers, and narrow port interfaces (`protocol` / `trait` / `interface`), such as `src/core/domain` and feature `Models/` + `Protocols/`. Must have zero dependencies on UI frameworks (`SwiftUI`, `Compose`), cloud SDKs (`FirebaseAuth`, `FirebaseFirestore`), or OS persistence/networking APIs.
* **Application Layer (Use Cases, Coordinators & ViewModels)**: Coordinates workflows and UI state by depending *only* on domain models and port abstractions injected via initializers. Application types must never instantiate concrete infrastructure adapters (`Firebase...`, `UserDefaults...`, raw sockets) directly.
* **Infrastructure Layer (Adapters & External Integrations)**: Implements domain ports for specific technologies—Firebase Auth/Firestore services, `UserDefaults`/Keychain stores, mDNS/Bonjour discovery, socket transport, and `CoreBridge` adapters. Translate third-party SDK types and errors into domain models and domain errors at the adapter boundary so SDK types never leak upward.
* **Composition Root (`App` Entry Point)**: Centralize concrete dependency creation and wiring solely at the app boundary (`AirShipApp.swift`, Android DI/application entry, `src/core/ffi`).
* **Feature-Internal Layering & Cross-Feature Isolation**: Structure non-trivial features into dedicated sub-folders (`Models/`, `Protocols/`, `Services/`, `ViewModels/`, `Views/`) rather than mixing networking, persistence, and UI in one file. Features must never reach into another feature's internal state or services directly—coordinate cross-feature interactions via shared domain protocols, streams, or callbacks wired at the composition root.
* **SDK & Vendor Isolation**: Always wrap external SDKs (Firebase, UniFFI, system permission/media frameworks) behind project-owned interfaces so offline mode, unit tests (`swift test`, `cargo test`, `testDebugUnitTest`), and future backend swaps require changing only the adapter.

**Function Granularity & Control Flow**

* **Small Function Bodies**: Functions and methods must not exceed 20 lines of executable code. Extract complex loops, parsing, or conditional branches into well-named private helper functions.
* **Single Level of Abstraction**: Every statements inside a function must operate at the same conceptual level. Do not mix low-level byte manipulation with high-level business workflow rules.
* **Cyclomatic Complexity & Guard Clauses**: Maximum cyclomatic complexity per function is 4. Use early returns (`guard let` in Swift, ` ?: return` in Kotlin, `?` operator in Rust) to eliminate nested `if/else` pyramids (max indentation depth: 2 levels).

**SOLID Principles**

* **Single Responsibility (SRP)**: Each class, struct, or Rust module must have exactly one reason to change (e.g., separate `MdnsAdvertiser` from `MdnsBrowser`, and separate `TrustEvaluator` from `FileStreamWriter`).
* **Open/Closed (OCP)**: Extend transfer media types (`Photos`, `Camera`, `Files`, `Text`) and discovery transports via traits/protocols/interfaces without modifying existing transfer engine pipelines.
* **Liskov Substitution (LSP)**: Mock discovery services, loop-back socket streams, and in-memory trust stores must be 100% substitutable for production implementations without altering caller behavior.
* **Interface Segregation (ISP)**: Split narrow consumer interfaces (`TrustReadStore`, `TrustWriteStore`, `PackageSender`, `PackageReceiver`) rather than exposing monolithic manager interfaces.
* **Dependency Inversion (DIP)**: UI ViewModels and high-level Rust orchestrators must depend exclusively on traits (`trait`, `protocol`, `interface`), injected via constructor initialization.

**Law of Demeter (Principle of Least Knowledge)**

* **No Train-Wreck Chaining**: Never chain more than one dot accessor across distinct object boundaries (forbid `peerManager.getSession().getSocket().getConfig().setPort()`).
* **Tell, Don't Ask**: Objects and structs must expose domain behavior methods (`peer.evaluateAutoDownloadPermission(for: manifest)`) rather than exposing internal mutable state for callers to inspect.

**Descriptive Naming & Immutability**

* **Intention-Revealing Identifiers**: Use full, unambiguous domain names (`trustedPeerFingerprints`, `pendingPackageManifest`, `incomingByteStream`). Single-letter variables (`x`, `p`, `d`) and vague terms (`data`, `manager`, `helper`, `info`, `util`) are strictly forbidden.
* **Immutability by Default**: Declare all variables immutable by default (`let` in Rust and Swift, `val` in Kotlin). State mutation must be isolated inside thread-safe actors (`actor` in Swift, `Mutex`/`RwLock` in Rust, `StateFlow` in Kotlin).

**Small incremental commits**: Each commit must implement a single feature, bug fix, or refactor. Avoid large monolithic commits that mix unrelated changes. If a feature with multiple sub-tasks is required, break it into a series of smaller commits with descriptive messages. All code changes and implementations are to be reviewed before commited.

## 6. Error Handling, Concurrency & Platform Mandates

**Zero Unhandled Crashes**

* **Rust (src/core)**: Ban `.unwrap()`, `.expect()`, and `panic!()` in all production paths. Every fallible function must return `Result<T, AirShipError>` mapped to a UniFFI error enum.
* **Swift (src/ios)**: Ban force-unwrapping (`!`), `try!`, and `as!`. Handle all FFI throws using structured `do/catch` blocks mapped to localized UI error states.
* **Kotlin (src/android)**: Ban the non-null assertion operator (`!!`). Wrap asynchronous operations in sealed result states (` TransferUiState.Error`).

**Platform Permissions & OS Lifecycle Requirements**

* **iOS (Info.plist & Entitlements)**:
* Configure `NSLocalNetworkUsageDescription` and `NSBonjourServices` (`_airship._tcp`) for local peer discovery. `BonjourPortAdvertiser` and `BonjourEndpointResolver` (`dnssd`) advertise/resolve Rust's bound TCP port without opening a second listening socket.
* Configure `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription` for the Camera and Photos package builders.
* Acquire `UIApplication.beginBackgroundTask` assertions (`BackgroundTransferAssertion`) around active Rust FFI transfers so iOS does not suspend sockets mid-download.

* **Android (AndroidManifest.xml & Services)**:
* Request `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, and `NEARBY_WIFI_DEVICES` (with `neverForLocation` flag on Android 13+).
* Acquire and release `WifiManager.MulticastLock` strictly during active mDNS discovery sessions to preserve battery.
* Run active file transfers inside a `ForegroundService` (`connectedDevice` / `dataSync` type) with persistent notification progress and write received files via `MediaStore` or Storage Access Framework (SAF). Keep `com.sun.jna.**` and `uniffi.**` in `proguard-rules.pro` for minified (`isMinifyEnabled = true`) release builds once JNA/UniFFI is integrated.

## 7. Testing & Verification Requirements

* **Core Unit & Integration Tests**: Every module in **src/core** requires unit tests covering both trusted (auto-accept) and untrusted (manual accept) state transitions using in-memory loopback TLS streams before binding generation.
* **ViewModel & Bridge Integration Tests**: Both **src/ios** and **src/android** ViewModels must test state transitions (Empty -> Staged -> Sending -> Completed, and Waiting -> Package Received -> Downloading) using fake/mock bridge stubs (`MockCoreBridge`), while `RustCoreBridgeIntegrationTests` verifies loopback transfers through `RustAirShipCoreBridge` + Rust FFI.
* **Pre-Commit Verification**: Code agents must verify the following pass with zero warnings before completing any task:
  * Rust: `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings`, and `cargo test --workspace`.
  * iOS: Run `./scripts/build-ios-rust.sh` whenever `src/core` changes (or on a clean checkout, since `AirShipCoreFFI.xcframework` and `src/ios/CoreBridge/Generated` are gitignored), then run `swift test --package-path src/ios` and `xcodebuild build -project src/ios/AirShip.xcodeproj -scheme AirShip -destination 'generic/platform=iOS Simulator' ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO` (using `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if `xcode-select` points to CommandLineTools).
  * Android: `./src/android/gradlew -p src/android testDebugUnitTest` (plus `./src/android/gradlew -p src/android assembleDebug`).

## 8. Firebase Authentication & Firestore Cloud Sync

AirShip uses **Firebase Authentication** (Email/Password) and **Cloud Firestore** to back user profiles, cloud-synced Trust Lists, and `USER_NAME_ID` directory lookup while keeping LAN P2P data transfers 100% offline.

**Authentication Gate & Offline Behavior**

* **Provider & App Config**: Email/Password sign-in is enabled in Firebase Auth (`FirebaseAuth`). On iOS, `FirebaseAppCheckConfigurator.configureAppCheckAndFirebase()` runs in `src/ios/AirShipApp.swift` with `GoogleService-Info.plist` and `FirebaseAppCheck` (Debug provider for development/Simulator, App Attest for release).
* **Gated Capabilities**: Anonymous/signed-out users may still send and receive files over LAN with **manual approval required** on every incoming package. **Adding trusted peers, toggling trust (`isTrusted`), and authorizing automatic downloads are strictly locked behind an authenticated Firebase account.**
* **Sign-Out & Deletion**: Signing out revokes active cloud-synced trust/auto-download privileges locally and unregisters the current device from `users/{uid}/devices/{userNameId}` and `peerDirectory/{userNameId}` while preserving local `deviceName` and `identity.json`. Account deletion re-authenticates the user, revokes local trust, deletes all `users/{uid}/devices` and corresponding `peerDirectory/{userNameId}` entries before removing `users/{uid}`, and deletes the Firebase Auth user; email updates must follow Firebase's verification-before-update flow (`sendEmailVerification(beforeUpdatingEmail:)`).
* **Clean Architecture Boundary**: Keep `AirShipKit` (`src/ios/Package.swift`) protocol-driven (`UserAccountStoring`, `AuthSessionProviding`, `DeviceRegistrySyncing`, `PeerDirectoryLookingUp`, `OwnAccountDeviceProviding`, trust sync protocols) with no direct Firebase dependency inside unit-tested domain/ViewModel protocols unless explicitly migrated; inject concrete Firebase/Firestore adapters (`FirebaseAuthAdapter`, `FirestoreUserAccountStore`, `FirestoreDeviceRegistry`) at the app composition root (`AirShipApp.swift`; Android auth/cloud sync is pending).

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
  * *(Does not store `avatarEmoji`; `users/{uid}.avatarEmoji` is the authoritative account emoji.)*
* **`peerDirectory/{userNameId}` (Top-level exact-ID lookup index)**:
  * `ownerUid` (`string`, Firebase Auth `uid` of the device owner)
  * `userNameId` (`string`, matches document ID)
	* `avatarEmoji` (`string`, single emoji character, mirrors `users/{ownerUid}.avatarEmoji` for public discovery)
  * `displayAlias` (`string`)
  * `deviceName` (`string`, physical device label)
  * `fingerprintHex` (`string`)
  * `updatedAt` (`timestamp`, `FieldValue.serverTimestamp()`)
  * *(Does not store `avatarEmoji`; `users/{uid}.avatarEmoji` is authoritative, and peer emojis refresh locally via Bonjour `emoji` TXT discovery.)*

**Security Rules & Data Exclusion Mandates**

* **Deployed Firestore Rules Contract (`firestore.rules`)**:
  * `users/{uid}` and its `trustedContacts` and `devices` subcollections allow `read, write` only when `request.auth != null && request.auth.uid == uid`.
  * `peerDirectory/{userNameId}` allows `get` for signed-in users (`request.auth != null`), explicitly denies `list` (`allow list: if false;` to prevent user enumeration/scraping), allows `create, update` only when `request.resource.data.ownerUid == request.auth.uid`, and allows `delete` only when `resource.data.ownerUid == request.auth.uid`.
* **Never Store in Firestore**:
  * Ed25519 **private keys** (must remain local on-device).
  * Ephemeral LAN IP addresses or socket ports (discovered dynamically via mDNS / UDP port 53317).
  * Transferred file bytes or pasted text payloads (always streamed directly P2P over LAN).
