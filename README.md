<div align="center">
  <img src="doc/app_icon.png" alt="Icono de AirShip" width="144">
  <h1>AirShip</h1>
  <p>Comparte archivos y texto entre dispositivos cercanos, directamente en tu red local.</p>
</div>

<p align="center">
  <strong>iOS · Android · Rust</strong>
</p>

## Descripción

AirShip es una aplicación móvil nativa para **iOS** y **Android** diseñada para enviar y recibir paquetes de archivos y texto directamente entre dispositivos conectados a una misma red local (Wi-Fi o punto de acceso móvil), sin servidores intermedios ni conexión a internet para las transferencias.

Para garantizar un comportamiento idéntico en ambas plataformas sin duplicar lógica crítica, AirShip reúne la identidad criptográfica Ed25519, la persistencia atómica en JSON, la evaluación de confianza y el protocolo TCP de transferencia en un núcleo compartido en **Rust** conectado mediante **UniFFI 0.28**. De forma opcional, **Firebase Authentication** y **Cloud Firestore** sincronizan la cuenta de usuario, el registro de dispositivos y la lista de confianza, manteniendo siempre los archivos y las claves privadas dentro del dispositivo y la red local.

## Autores

- Félix Miguel Velásquez
- Cristina Santana Martín

## Funcionalidades

- **Transferencia directa en red local**: envío y recepción por TCP sin servidores de relé, con fragmentación en bloques y verificación de tamaño y suma **SHA-256** por elemento.
- **Paquetes multi-origen**: preparación de envíos con archivos del sistema, fotografías de la galería, capturas de cámara y texto pegado.
- **Descubrimiento automático y búsqueda directa**: anuncio y detección local mediante mDNS (`_airship._tcp.local.`), además de búsqueda de contactos por `USER_NAME_ID`.
- **Lista de confianza y control de recepción**:
  - **Descarga automática (`HTTP 200`)** cuando hay sesión iniciada en Firebase y el remitente figura como contacto de confianza con huella criptográfica verificada.
  - **Aprobación manual (`HTTP 202`)** con descarga selectiva o completa cuando el remitente no es de confianza o no hay sesión activa.
- **Navegación unificada en tres pestañas**:
  - **Transferencias** (abre directamente en *Recibir* con conmutador superior *Enviar* / *Recibir*).
  - **Lista de confianza** (puerta de acceso si no hay sesión, búsqueda, alta por `USER_NAME_ID`, alternancia de confianza y eliminación).
  - **Ajustes** (perfil/cuenta, permisos del sistema, diagnóstico de red local y apariencia *Auto* / *Claro* / *Oscuro*).
- **Localización nativa**: soporte completo en español e inglés.

## Arquitectura del sistema

El proyecto sigue una **arquitectura limpia por capas y separación hexagonal (puertos y adaptadores)** replicada de forma simétrica en los clientes nativos sobre el núcleo Rust:

1. **Núcleo compartido (`src/core`)**: identidad Ed25519, persistencia local atómica, evaluación de confianza y protocolo binario TCP (`0x01`–`0x09`) expuesto por UniFFI (`AirShipCoreController`).
2. **Dominio puro y sistema de diseño**: modelos, 5 puertos principales segregados (`LocalIdentityPort`, `NetworkTransportPort`, `PeerDirectoryPort`, `PackageSenderPort`, `PackageReceiverPort`), casos de uso, coordinadores y componentes reutilizables de UI (`FloatingBottomBar`, `PeerRadarView`, `SegmentedToggle`, `AirShipFeedbackCard`).
3. **Infraestructura**: adaptadores FFI y de sistema operativo (Bonjour/`dnssd` y tareas en segundo plano en iOS; `NsdManager`, `MulticastLock`, servicio en primer plano y `MediaStore` en Android) y adaptadores opcionales de Firebase con respaldo en memoria.
4. **Funcionalidades (`transfer`, `trustlist`, `auth`, `settings`)**: ViewModels con flujo de datos unidireccional (UDF) y pantallas nativas en SwiftUI y Jetpack Compose.
5. **Cubierta de aplicación (`AppContainer`)**: composición manual de dependencias y coordinación del ciclo de vida.

Consulta el detalle de cada implementación en su documentación específica:

- [Núcleo compartido en Rust (`src/core/README.md`)](src/core/README.md)
- [Cliente iOS (`src/ios/README.md`)](src/ios/README.md)
- [Cliente Android (`src/android/README.md`)](src/android/README.md)

## Estructura del repositorio

```text
AirShip/
├── .github/workflows/       # Integración continua (core, android, ios)
├── doc/                     # Memoria técnica del proyecto en LaTeX e ilustraciones
├── scripts/                 # Scripts de compilación FFI (iOS/Android) y cobertura unificada
├── src/
│   ├── core/                # Núcleo compartido en Rust (6 crates + README)
│   ├── ios/                 # Cliente nativo iOS en Swift 6.2 y SwiftUI
│   └── android/             # Cliente nativo Android en Kotlin 2 y Jetpack Compose
├── Cargo.toml               # Workspace raíz de Rust (edición 2024)
├── firestore.rules          # Reglas de acceso de Cloud Firestore
└── gradlew                  # Wrapper delegador hacia Gradle en src/android
```

## Requisitos e instalación

AirShip se compila directamente desde el código fuente del repositorio.

### Requisitos generales

- **Git** y **Rust estable** (`rustc >= 1.85`, edición `2024`, `clippy` y `rustfmt`).
- **iOS**: macOS con Xcode compatible con Swift `6.2` y objetivos iOS/macOS `26`, además de los targets de Rust para Apple:

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin
# Opcional para simuladores Intel:
# rustup target add x86_64-apple-ios
```

- **Android**: Android Studio (AGP `9.5.1`, Kotlin `2.2.10`), Android SDK Platform `37` (`minSdk 26`, `targetSdk 37`) y JDK `17+` (en CI se utiliza JDK `25` Temurin). Si compilas la librería nativa `.so` localmente, añade `cargo-ndk`, Android NDK y los targets Android de Rust.

### Obtener el código

```bash
git clone https://github.com/SkinnyDevi/AirShip.git
cd AirShip
```

### Ejecutar en iOS

`src/ios/Frameworks/AirShipCoreFFI.xcframework` y `src/ios/CoreBridge/Generated/` no se versionan en Git. Antes de abrir Xcode o compilar SwiftPM (y tras modificar `src/core`), genera el XCFramework y los enlaces Swift desde la raíz:

```bash
./scripts/build-ios-rust.sh
```

> **Nota**: Firebase es opcional; si no añades `src/ios/GoogleService-Info.plist` (ignorado por Git), la app utiliza adaptadores en memoria para cuenta y contactos mientras mantiene la transferencia local con aprobación manual. Si `xcode-select` apunta a CommandLineTools, exporta `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

Después, abre `src/ios/AirShip.xcodeproj` en Xcode, selecciona el esquema `AirShip` y ejecuta sobre un simulador o iPhone, o compila desde la terminal:

```bash
cd src/ios
swift build
swift test --no-parallel

xcodebuild build \
  -project AirShip.xcodeproj \
  -scheme AirShip \
  -destination 'generic/platform=iOS Simulator' \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO
```

### Ejecutar en Android

Genera los enlaces Kotlin (o también las librerías nativas `.so` si tienes NDK instalado) desde la raíz:

```bash
# Compila libairship_ffi.so (arm64-v8a, armeabi-v7a, x86_64) y genera enlaces Kotlin:
./scripts/build-android-rust.sh

# O solo regenera los enlaces Kotlin (suficiente para tests JVM y compilación Gradle):
./scripts/build-android-rust.sh --bindings-only
```

> **Nota**: `src/android/app/google-services.json` es opcional y está ignorado por Git; Gradle solo aplica el plugin `google-services` si el archivo existe y, sin él, `FirebaseAppBootstrap` usa adaptadores en memoria.

Abre `src/android/` en Android Studio y ejecuta la configuración `app` en un emulador o dispositivo (Android 8.0 / API 26+), o usa Gradle desde la terminal:

```bash
cd src/android
./gradlew assembleDebug
./gradlew installDebug
```

## Validación, cobertura e integración continua

### Comandos de verificación local

| Componente | Validación |
| --- | --- |
| **Rust Core** (26 pruebas) | `cargo fmt --all -- --check && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace` |
| **iOS / SwiftPM** (238 pruebas) | `cd src/ios && swift test --no-parallel` |
| **Android / JVM** (100 pruebas) | `cd src/android && ./gradlew testDebugUnitTest && ./gradlew assembleDebug` |
| **Cobertura unificada** | `./scripts/coverage.sh` (consolida LLVM + JaCoCo en `./coverage/` mediante `scripts/merge-coverage.py`) |

### Flujos de GitHub Actions

Los workflows de `.github/workflows/` automatizan estas comprobaciones sin publicar artefactos de distribución:

| Workflow | Rama(s) | Comprobaciones |
| --- | --- | --- |
| `core-test.yml` | `develop`, `master` | `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets -- -D warnings` y `cargo test --workspace` (`ubuntu-latest`). |
| `android-test.yml` | `develop`, `master` | `./scripts/build-android-rust.sh --bindings-only`, JDK 25, SDK Platform 37.0, `./gradlew testDebugUnitTest` y `assembleDebug` (`ubuntu-latest`). |
| `ios-test.yml` | `master` | `./scripts/build-ios-rust.sh`, `swift build`, `swift test --no-parallel` y build `arm64` para simulador iOS (`macos-26`). |

## Licencia

El workspace de Rust declara licencia dual **MIT o Apache-2.0** (`Cargo.toml`).
