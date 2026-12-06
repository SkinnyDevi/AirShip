<div align="center">
  <img src="doc/app_icon.png" alt="Icono de AirShip" width="144">
  <h1>AirShip</h1>
  <p>Comparte archivos y texto entre dispositivos cercanos, directamente en tu red local.</p>
</div>

<p align="center">
  <strong>iOS · Android · Rust</strong>
</p>

## Descripción

AirShip es una aplicación nativa para enviar y recibir paquetes de archivos o texto entre dispositivos conectados a una red local. Incluye descubrimiento de dispositivos cercanos y una lista de confianza para gestionar los contactos y los permisos de recepción.

## Autores

- Felix Miguel Velasquez
- Cristina Santana Martin

## Funcionalidades

- Envío y recepción de paquetes en la red local.
- Preparación de paquetes con archivos, fotografías y texto.
- Descubrimiento y selección de dispositivos cercanos.
- Lista de contactos con opciones para añadir, eliminar y gestionar la confianza.
- Interfaz nativa para iOS y Android.
- Ajustes de identidad, alias y estado de red.

## Instalación y ejecución

AirShip se ejecuta desde el código fuente del repositorio. Para instalar una versión de desarrollo, sigue los pasos de la plataforma correspondiente.

### Requisitos

- Git.
- Rust estable (`rustc` con soporte para la edición 2024, `clippy` y `rustfmt`).
- Para **iOS**: Xcode compatible con iOS 26 y Swift 6.2, además de los targets de Rust para Apple:

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin
# Opcional, solo si necesitas compatibilidad con simuladores Intel:
# rustup target add x86_64-apple-ios
```

- Para **Android**: Android Studio, Android SDK Platform 37 y JDK 25.

### Obtener el código

```bash
git clone https://github.com/SkinnyDevi/AirShip.git
cd AirShip
```

### Android

Abre `src/android` en Android Studio y ejecuta la configuración de aplicación en un emulador o dispositivo conectado. También puedes construir e instalar la versión de depuración desde la terminal:

```bash
cd src/android
./gradlew assembleDebug
./gradlew installDebug
```

El proyecto requiere Android 8.0 (API 26) o posterior.

### iOS

`src/ios/Frameworks/AirShipCoreFFI.xcframework` y `src/ios/CoreBridge/Generated/` no se versionan en Git. Antes de abrir Xcode o ejecutar SwiftPM (y cada vez que modifiques `src/core`), genera el XCFramework y los bindings Swift desde la raíz del repositorio:

```bash
./scripts/build-ios-rust.sh
```

> Si `xcode-select` apunta a CommandLineTools en lugar de Xcode, exporta `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` antes de ejecutar el script o `swift`/`xcodebuild`.
> Además, `src/ios/GoogleService-Info.plist` está ignorado por Git; añade tu archivo de configuración de Firebase en `src/ios/GoogleService-Info.plist` para ejecutar la app con Firebase.

Después, abre `src/ios/AirShip.xcodeproj` en Xcode, selecciona el esquema `AirShip` y elige un simulador o dispositivo compatible. Pulsa **Run** para compilar e iniciar la aplicación.

Para compilar y ejecutar las pruebas del paquete Swift o la app de simulador (`arm64`) desde la terminal:

```bash
cd src/ios
swift build
swift test

xcodebuild build \
  -project AirShip.xcodeproj \
  -scheme AirShip \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO
```

## Guía para desarrolladores

### Arquitectura del repositorio

El repositorio separa el núcleo compartido de los clientes nativos:

```text
AirShip/
├── .github/workflows/       # Integración continua
├── scripts/                 # Scripts de compilación para artefactos FFI (iOS XCFramework)
├── src/
│   ├── core/                # Núcleo compartido en Rust
│   ├── android/             # Aplicación nativa Kotlin y Jetpack Compose
│   └── ios/                 # Aplicación nativa Swift y SwiftUI
├── Cargo.toml               # Workspace de Rust
└── gradlew                  # Acceso al wrapper de Gradle de Android
```

Las interfaces de cada plataforma se comunican con sus servicios de red y transferencia a través de una capa de integración con el núcleo.

### Núcleo Rust

El workspace raíz agrupa seis crates en `src/core`. Sus dependencias siguen una dirección ascendente: las capas de interfaz y transporte consumen las capas de dominio y tipos básicos.

| Crate | Responsabilidad |
| --- | --- |
| `primitives` | Tipos básicos, identificadores, huellas criptográficas, búferes y errores. |
| `domain` | Entidades de pares, manifiestos de paquetes y evaluación de confianza. |
| `crypto` | Identidad Ed25519 persistente (`identity.json`) y verificación de huellas. |
| `storage` | Persistencia JSON atómica (`peers.json`, `transfer_logs.json`) y almacenes en memoria. |
| `network` | Protocolo binario TCP (`0x01`–`0x09`) con manifiestos JSON y verificación SHA-256. |
| `ffi` | Controlador UniFFI (`AirShipCoreController`), callbacks y CLI `uniffi-bindgen`. |

Comandos de validación:

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
```

### Arquitectura Kotlin

La aplicación Android usa Kotlin y Jetpack Compose. `src/android/app` contiene la configuración de Android y el punto de entrada; los directorios `corebridge`, `designsystem`, `features` y `service` organizan, respectivamente, la integración con el núcleo, los componentes visuales compartidos, las pantallas por funcionalidad y los servicios.

`MainActivity` construye los modelos de vista y el puente con el núcleo, configura la interfaz Compose y coordina las pestañas principales: transferencias, lista de confianza y ajustes. Las operaciones asíncronas se apoyan en corrutinas.

Pruebas y compilación:

```bash
cd src/android
./gradlew testDebugUnitTest
./gradlew assembleDebug
```

### Arquitectura Swift

El cliente iOS está organizado como un paquete Swift (`AirShipKit` + `AirShipCoreBindings` + `AirShipCoreFFI`) y un proyecto Xcode (`AirShip.xcodeproj`). `CoreBridge` separa los modelos/protocolos (`Models/`, `Protocols/`), los adaptadores nativos de Apple (`Platform/`: Bonjour vía `Network`/`dnssd`, aserciones en segundo plano y recuperación de red), el puente de producción sobre Rust (`RustCore/`: `RustAirShipCoreBridge`), los bindings generados (`Generated/`), los stubs de prueba (`Mock/`) y el código legado solo-Swift (`Native/`).

`Features` agrupa las pantallas y ViewModels (`Auth`, `Home`, `Send`, `Receive`, `TrustList`, `Settings`), y `Components` contiene los elementos reutilizables de SwiftUI. El punto de entrada `src/ios/AirShipApp.swift` conecta `RustAirShipCoreBridge` con los ViewModels, y las pruebas en `src/ios/Tests` validan tanto los ViewModels (`MockCoreBridge`) como transferencias loopback completas contra Rust (`RustCoreBridgeIntegrationTests`).

Validación del paquete (tras ejecutar `./scripts/build-ios-rust.sh` desde la raíz):

```bash
cd src/ios
swift build
swift test
```

### Flujos de GitHub Actions

Los workflows de `.github/workflows` ejecutan comprobaciones en las ramas indicadas:

| Workflow | Rama(s) | Comprobaciones |
| --- | --- | --- |
| `core-test.yml` | `develop`, `master` | Formato Rust, Clippy (`--all-targets`) y pruebas del workspace. |
| `android-test.yml` | `develop`, `master` | Pruebas unitarias Android y generación del APK de depuración. |
| `ios-test.yml` | `master` | Compilación de `AirShipCoreFFI.xcframework` y bindings Swift (`./scripts/build-ios-rust.sh`), pruebas SwiftPM y build `arm64` para simulador iOS. |

## Licencia

El manifiesto del workspace Rust declara licencia dual **MIT o Apache-2.0** para sus crates.
