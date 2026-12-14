# Cliente Android de AirShip (`src/android`)

Cliente nativo de AirShip para Android en **Kotlin 2 (`2.2.10`) + Jetpack Compose (`1.12.1`) / Material 3 (`1.3.1`)** (`minSdk = 26`, `compileSdk = 37`, `targetSdk = 37`, bytecode Java 17, AGP `9.5.1`), que consume el núcleo compartido en Rust (`libairship_ffi.so`) a través de `:core:bindings` (UniFFI + JNA `5.15.0`).

## Cómo funciona

El cliente Android replica la **arquitectura limpia / hexagonal simétrica en 5 capas** del cliente iOS, apoyándose en corrutinas de Kotlin (`1.10.1`), `StateFlow` y una raíz de composición vinculada al proceso:

1. **Raíz de composición (`app/src/main/java/com/skdvcsm/airship/`)**: `AirShipApplication` posee la instancia única de `AppContainer` con ámbito de proceso, y `MainActivity` obtiene los ViewModels mediante `AirShipViewModelFactory` (con márgenes seguros *edge-to-edge*) para que los sockets TCP activos, el descubrimiento NSD y el estado de UI sobrevivan a rotaciones y cambios de configuración.
2. **Dominio puro (`core/domain/`)**: entidades puras, puertos segregados del núcleo y de la nube, adaptadores en memoria, coordinadores (`AccountDeviceRegistryCoordinator`, `TrustedContactsSyncCoordinator`), casos de uso, `SessionAwareUserProfileRepository`, `AppLifecycleCoordinator` y localización.
3. **Sistema de diseño (`core/designsystem/`)**: tokens compartidos de `AirShipTheme` para modo claro y oscuro, y componentes reutilizables de Compose (`FloatingBottomBar`, `SegmentedToggle`, `PeerRadarView`, `PeerEmojiAvatar`, `AirShipFeedbackCard`, `AirShipSnackbar`, `BlimpLogo`, `UiText`).
4. **Infraestructura (`core/bridge/`, `core/bindings/`, `core/firebase/`)**:
   - **`:core:bindings`**: módulo Gradle independiente que reúne los enlaces Kotlin generados por UniFFI (`core/bindings/generated/`, ignorados por Git) y la integración con JNA.
   - **`core/bridge/rustcore/`**: `RustAirShipCoreBridge` y `RustAirShipCoreFacade` ejecutan las llamadas bloqueantes al FFI de Rust sobre `Dispatchers.IO` (`CoroutineScope(SupervisorJob() + ioDispatcher)`), publican flujos `StateFlow` y devuelven resultados sellados `BridgeResult`, junto a `PeerDirectorySynchronizer` y `TransferSessionCoordinator`.
   - **`core/bridge/platform/`**: `NsdPortAdvertiser` y `NsdPeerBrowser` (`NsdManager`), `MulticastLockController` (`AirShipMdnsLock`, adquirido solo durante el descubrimiento activo), `AndroidWifiConnectivityMonitor` (detecta pérdida de Wi-Fi e interfaces de punto de acceso), `NetworkInterfaceRecoveryWorker`, `TransferForegroundService` (`connectedDevice` + `dataSync` gestionado por `ForegroundTransferGuard`), `MediaStoreStorageExporter` (staging en `cacheDir` → `MediaStore.Downloads` con `IS_PENDING` en Android 10+ o descargas externas en versiones anteriores), `ContentUriStreamAdapter`, `TransferVibrator` y `AndroidDeviceModelResolver`.
   - **`core/firebase/`**: `FirebaseAppBootstrap`, `FirebaseAuthAdapter`, `FirestoreUserAccountStore`, `FirestoreDeviceRegistry`, `FirestoreTrustedContactsStore` y `FirebaseNetworkGuard` (`ConnectivityManager` + tiempo límite `withCloudRequestTimeout` de `8000 ms`, exigiendo confirmación remota antes de guardar cambios locales de perfil o contactos). Firebase es opcional: si falta `google-services.json`, `FirebaseAppBootstrap` recurre a adaptadores en memoria.
5. **Funcionalidades (`feature/transfer`, `feature/trustlist`, `feature/auth`, `feature/settings`)**: cada módulo sigue el reparto `model/`, `port/`, `adapter/`, `viewmodel/` y `ui/` con `UiState` inmutable y flujo de datos unidireccional equivalente al de iOS.

> **Nota sobre Gradle y paquetes**: `settings.gradle.kts` declara `:core:bindings` y `:app`; `app/build.gradle.kts` integra `core/domain`, `core/designsystem`, `core/bridge/*`, `core/firebase` y `feature/*` mediante `sourceSets` para compilar todo bajo un único grafo de dependencias de Android manteniendo la separación por carpetas y paquetes. Además, el `applicationId` / `namespace` es `com.skdvcsm.airship`, mientras que el paquete Kotlin del punto de entrada bajo `app/src/main/java/com/skdvcsm/airship/` es `com.airship`.

## Estructura de directorios

```text
src/android/
├── build.gradle.kts            # Configuración raíz de Gradle y catálogo de plugins
├── settings.gradle.kts         # Incluye :core:bindings y :app
├── gradle/libs.versions.toml   # Catálogo de versiones de herramientas y dependencias
├── app/
│   ├── build.gradle.kts        # Configuración Android (SDK 37, minSdk 26, sourceSets, JaCoCo, R8)
│   ├── proguard-rules.pro      # Conserva las clases de JNA y UniFFI en builds release con R8
│   └── src/
│       ├── main/
│       │   ├── AndroidManifest.xml  # Permisos Wi-Fi/multicast, Wi-Fi cercano, cámara, medios y foreground service
│       │   ├── java/com/skdvcsm/airship/  # AirShipApplication, AppContainer, MainActivity, ViewModelFactory
│       │   └── res/                 # Recursos y cadenas localizadas (en / es)
│       └── test/java/com/airship/   # 16 archivos JUnit 4 + coroutines-test (100 pruebas unitarias JVM)
├── core/
│   ├── bindings/               # Módulo Gradle :core:bindings (Kotlin generado por UniFFI + JNA)
│   ├── bridge/                 # rustcore/, platform/, port/, adapter/ (MockCoreBridge) y legado native/
│   ├── designsystem/           # AirShipTheme y componentes Compose compartidos
│   ├── domain/                 # Modelos puros, puertos, casos de uso, coordinadores y ciclo de vida
│   └── firebase/               # Adaptadores opcionales Firebase Auth / Firestore y guarda de red
└── feature/                    # transfer/, trustlist/, auth/, settings/
```

## Requisitos

- **Android Studio** compatible con **AGP `9.5.1`** y **Kotlin `2.2.10`**.
- **Android SDK Platform 37** (`compileSdk = 37`, `targetSdk = 37`, `minSdk = 26`).
- **JDK 17+** (Gradle compila con destino Java 17; en CI se utiliza **JDK 25 Temurin**).
- **Para compilar las librerías nativas `.so` (opcional para pruebas JVM)**: toolchain de Rust (`aarch64-linux-android`, `armv7-linux-androideabi`, `x86_64-linux-android`), `cargo-ndk` y Android NDK.

## Compilación y ejecución

### 1. Generar los enlaces UniFFI y las librerías nativas

Los enlaces Kotlin generados (`core/bindings/generated/`) y las librerías nativas (`app/src/main/jniLibs/`) no se versionan en Git. Desde la raíz del repositorio:

```bash
# Compilación nativa completa (libairship_ffi.so para arm64-v8a, armeabi-v7a, x86_64 + enlaces Kotlin)
./scripts/build-android-rust.sh

# Solo enlaces Kotlin (suficiente para pruebas JVM y compilaciones debug sin NDK)
./scripts/build-android-rust.sh --bindings-only
```

> **Configuración opcional de Firebase**: coloca tu archivo `google-services.json` en `src/android/app/` (ignorado por Git). `app/build.gradle.kts` aplica el plugin `com.google.gms.google-services` únicamente cuando ese archivo existe.

### 2. Ejecutar en Android Studio

1. Selecciona **File > Open...** y abre el directorio **`src/android/`** (no la raíz del repositorio).
2. Espera a que finalice **Gradle Sync**.
3. Elige un emulador (API 26+) o dispositivo físico Android y ejecuta la configuración **`app`**.

### 3. Compilar y probar desde la terminal con Gradle

Desde `src/android/` (o usando el `./gradlew` delegador en la raíz):

```bash
cd src/android

# Ejecutar las 100 pruebas unitarias JVM (locale en-US fijado en testOptions)
./gradlew testDebugUnitTest

# Generar el APK de depuración
./gradlew assembleDebug

# Instalar el APK de depuración en un dispositivo o emulador conectado
./gradlew installDebug
```
