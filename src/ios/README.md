# Cliente iOS de AirShip (`src/ios`)

Cliente nativo de AirShip para iOS en **Swift 6.2 + SwiftUI** (paquete SwiftPM `AirShipKit` + proyecto `AirShip.xcodeproj`) orientado a **iOS 26 / macOS 26**, que consume el núcleo compartido en Rust (`AirShipCoreFFI.xcframework`) mediante los enlaces Swift generados con UniFFI (`AirShipCoreBindings`).

## Cómo funciona

El cliente iOS implementa una **arquitectura limpia / hexagonal simétrica en 5 capas** con flujo de datos unidireccional (UDF) e inyección de dependencias manual por constructor:

1. **Raíz de composición (`AirShipApp.swift` y `AppContainer.swift`)**: instancia `RustAirShipCoreFacade`, los adaptadores de plataforma, los servicios opcionales de Firebase, los coordinadores, los casos de uso y los ViewModels fuera de las vistas SwiftUI, trasladando los cambios de `scenePhase` a `AppLifecycleCoordinator`.
2. **Dominio puro (`Domain/` — `AirShipDomain`)**: cero dependencias externas. Define los modelos puros, los 5 puertos principales (`LocalIdentityPort`, `NetworkTransportPort`, `PeerDirectoryPort`, `PackageSenderPort`, `PackageReceiverPort`), puertos en la nube, adaptadores en memoria, casos de uso transversales (`SignOutUseCase`, `DeleteAccountUseCase`, `UpdateUserProfileUseCase`, `ResolveAndAddPeerUseCase`, `EvaluateIncomingPackageUseCase`), coordinadores (`AccountDeviceRegistryCoordinator`, `AccountSessionValidationCoordinator`, `TrustedContactsSyncCoordinator`), `SessionAwareUserProfileRepository` y localización.
3. **Sistema de diseño (`Components/` — `AirShipDesignSystem`)**: tokens de color para modo claro y oscuro (`AirShipTheme.swift`) y componentes reutilizables (`FloatingBottomBar`, `SegmentedToggleView`, `PeerRadarView`, `PeerEmojiAvatarView`, `AirShipFeedbackCard`, `BlimpLogoView`, `PasswordRequirementsChecklistView`).
4. **Infraestructura (`CoreBridge/` y `Firebase/`)**:
   - **`CoreBridge/RustCore/`**: `RustAirShipCoreFacade` despacha las llamadas síncronas al FFI de Rust en una cola concurrente dedicada (`com.skdvcsm.airship.rust.ffi`, `.userInitiated`) y publica el estado mediante `AsyncStream` (`identityStream`, `peersStream`, `networkStateStream`). El actor `NetworkTransportCoordinator` gestiona la escucha en puerto efímero `0` y los reinicios, junto con `PeerDirectorySynchronizer` y `TransferSessionCoordinator`.
   - **`CoreBridge/Platform/`**: descubrimiento Bonjour/mDNS mediante `dnssd` (`BonjourPortAdvertiser`, `BonjourPeerBrowser`, `BonjourEndpointResolver`), `BackgroundTransferAssertion` (`UIApplication.beginBackgroundTask`) para evitar que el sistema suspenda el socket durante una transferencia, `LiveNetworkPathMonitor` (`NWPathMonitor`), `NetworkInterfaceRecoveryWorker` y resolución del modelo de dispositivo/simulador.
   - **`Firebase/`**: `FirebaseAuthAdapter`, `FirestoreUserAccountStore`, `FirestoreDeviceRegistry`, `FirestoreTrustedContactsStore`, `FirebaseNetworkGuard` (`NWPathMonitor` + tiempo máximo de espera `CloudRequestTimeout` de 8 s que exige confirmación remota antes de mutar perfil o contactos locales) y `FirebaseAppCheckConfigurator` (proveedor Debug frente a App Attest). Si falta `GoogleService-Info.plist`, `AppContainer` usa adaptadores en memoria para que las transferencias locales sigan funcionando con aprobación manual.
   - **`CoreBridge/Generated/`** y **`CoreBridge/Native/`**: salida de UniFFI ignorada por Git (`AirShipCoreBindings`, en modo de lenguaje Swift 5) y código legado solo-Swift aislado en `AirShipLegacyNative`.
5. **Funcionalidades (`Features/`)**: `Transfer`, `TrustList`, `Auth` y `Settings`, divididas cada una en `Model/`, `Port/`, `Adapter/`, `ViewModel/` (`@MainActor ObservableObject`) y `UI/`. La pestaña 1 abre directamente en **Recibir** con conmutador superior `Enviar`/`Recibir`; la pestaña 2 aloja la **Lista de confianza** protegida por sesión; la pestaña 3 agrupa **Ajustes** (perfil/cuenta, permisos, diagnóstico de red local y apariencia).

## Estructura de directorios

```text
src/ios/
├── AirShip.xcodeproj/       # Proyecto Xcode de la app iOS (target y esquema AirShip)
├── Package.swift            # Manifiesto SwiftPM (módulos AirShipKit y 6 targets de prueba)
├── AirShipApp.swift         # Punto de entrada y puente de ciclo de vida (scenePhase)
├── AppContainer.swift       # Raíz de composición e inyección manual de dependencias
├── Domain/                  # Modelos puros, puertos, casos de uso, coordinadores y localización
├── Components/              # Tokens visuales y componentes SwiftUI compartidos
├── CoreBridge/              # Fachada RustCore, Platform (dnssd/NWPathMonitor), Generated y Mock
├── Firebase/                # Adaptadores opcionales de Firebase Auth / Firestore / App Check
├── Features/                # Transfer, TrustList, Auth y Settings (Model/Port/Adapter/ViewModel/UI)
├── Frameworks/              # Salida de AirShipCoreFFI.xcframework (ignorada por Git)
├── Info.plist               # Permisos de red local, Bonjour (_airship._tcp), cámara, fotos y segundo plano
├── InfoPlist.xcstrings      # Descripciones localizadas de permisos del sistema (en / es)
└── Tests/                   # 6 targets XCTest + AirShipTestSupport (238 pruebas con dobles y TCP loopback)
```

## Requisitos

- **macOS con Xcode** compatible con **Swift 6.2** y los SDK de **iOS 26 / macOS 26**.
- **Toolchain de Rust** con los targets de Apple:
  ```bash
  rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin
  # Opcional para simuladores Intel:
  # rustup target add x86_64-apple-ios
  ```
- Asegura que `xcode-select` apunte a `Xcode.app` (o exporta `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`).

## Compilación y ejecución

### 1. Generar el XCFramework de Rust y los enlaces Swift

`src/ios/Frameworks/AirShipCoreFFI.xcframework` y `src/ios/CoreBridge/Generated/` no se versionan en Git. Desde la raíz del repositorio ejecuta:

```bash
./scripts/build-ios-rust.sh
```

> **Configuración opcional de Firebase**: coloca tu archivo `GoogleService-Info.plist` dentro de `src/ios/` (ignorado por Git). Sin él, `AppContainer` funciona con adaptadores en memoria; en CI se crea un plist vacío de marcador para compilar el simulador.

### 2. Ejecutar en Xcode (`AirShip.xcodeproj`)

1. Abre `src/ios/AirShip.xcodeproj` en Xcode.
2. Selecciona el esquema **AirShip** y un **Simulador de iOS** o un **iPhone** conectado (configura *Signing & Capabilities* en dispositivo físico).
3. Compila y ejecuta (`Cmd + R`).

### 3. Compilar y probar desde la terminal (`Package.swift` y `xcodebuild`)

```bash
cd src/ios

# Compilar el paquete SwiftPM y ejecutar las 238 pruebas XCTest
swift build
swift test --no-parallel

# Compilar el target de la app para simulador iOS (arm64, sin firma)
xcodebuild build \
  -project AirShip.xcodeproj \
  -scheme AirShip \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO
```

## Localización

AirShip ofrece soporte nativo en **inglés (`en`)** y **español (`es`)** mediante *String Catalogs*:

- [`Domain/Localization/AirShipLocalization.swift`](Domain/Localization/AirShipLocalization.swift): utilidades seguras sobre `Bundle.module` (`AirShipLocalization.string(...)`, `Text(airshipLocalized:)`).
- [`Domain/Resources/Localizable.xcstrings`](Domain/Resources/Localizable.xcstrings): textos de interfaz, estados de los ViewModels y errores tipados de dominio y puente.
- [`InfoPlist.xcstrings`](InfoPlist.xcstrings): descripciones de uso de permisos del sistema (`NSCameraUsageDescription`, `NSLocalNetworkUsageDescription`, `NSPhotoLibraryUsageDescription`).
- **Idioma de la app y Firebase**: **Ajustes → Permisos → Idioma** abre los ajustes de iOS de la aplicación, y `FirebaseAuthAdapter` llama a `auth.useAppLanguage()` para que los correos de Firebase coincidan con el idioma activo.

Para añadir un nuevo idioma, registra el código en `AirShip.xcodeproj/project.pbxproj` e `Info.plist`, traduce ambos catálogos `.xcstrings` y añade el idioma a `supportedCatalogLocales` en [`Tests/DomainTests/AirShipLocalizationTests.swift`](Tests/DomainTests/AirShipLocalizationTests.swift).
