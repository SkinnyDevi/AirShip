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

## Objetivos

- Desarrollar clientes nativos simétricos en **Swift 6.2 / SwiftUI** (iOS) y **Kotlin 2 / Jetpack Compose** (Android) sobre un núcleo único en **Rust** para que el protocolo de red, la criptografía y la evaluación de confianza se comporten de forma idéntica en ambos sistemas.
- Permitir el intercambio directo de archivos, fotografías, capturas de cámara y texto en red local mediante descubrimiento automático (**Bonjour / mDNS** en iOS y **NsdManager / MulticastLock** en Android) y transferencia TCP en bloques con verificación **SHA-256**.
- Proteger la recepción mediante una puerta de confianza vinculada a cuentas autenticadas en **Firebase**: descarga automática (`HTTP 200`) solo para contactos marcados con huella coincidente y aprobación manual (`HTTP 202`) en el resto de casos.
- Validar el sistema mediante pruebas automatizadas en las tres pilas tecnológicas, cobertura unificada e integración continua en GitHub Actions.

## Autores

- Félix Miguel Velásquez
- Cristina Santana Martín

## Funcionalidades

- [Tabla Kanban de tareas en Trello](https://trello.com/b/vSa7EgmV/airship)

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

## Capturas de pantalla

<table>
  <tr>
    <th align="center">Envío de paquetes (iOS)</th>
    <th align="center">Envío de paquetes (Android)</th>
    <th align="center">Recepción en radar (iOS)</th>
    <th align="center">Recepción en radar (Android)</th>
  </tr>
  <tr>
    <td align="center"><img src="doc/Ilustraciones/airship_ios_send_view.PNG" alt="Pantalla de envío en iOS" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_android_send_view.jpeg" alt="Pantalla de envío en Android" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_ios_receive_view.png" alt="Pantalla de recepción en iOS" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_android_receive_view.jpeg" alt="Pantalla de recepción en Android" width="210"></td>
  </tr>
  <tr>
    <th align="center">Selector de pares (iOS)</th>
    <th align="center">Selector de pares (Android)</th>
    <th align="center">Lista de confianza (iOS)</th>
    <th align="center">Lista de confianza (Android)</th>
  </tr>
  <tr>
    <td align="center"><img src="doc/Ilustraciones/airship_ios_package_send_list_view.png" alt="Selector de destinatarios en iOS" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_android_transfer_selector_pares_list.jpeg" alt="Selector de destinatarios en Android" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_ios_social_list_logged_in.png" alt="Lista de confianza en iOS" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_android_trustlist.jpeg" alt="Lista de confianza en Android" width="210"></td>
  </tr>
  <tr>
    <th align="center">Ajustes (iOS)</th>
    <th align="center">Ajustes (Android)</th>
    <th align="center">Aprobación manual</th>
    <th align="center">Recepción completada</th>
  </tr>
  <tr>
    <td align="center"><img src="doc/Ilustraciones/airship_ios_settings_view.png" alt="Ajustes en iOS" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_android_settings.jpeg" alt="Ajustes en Android" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_prueba_manual_puerta_de_confianza_receive.png" alt="Paquete pendiente de aprobación manual" width="210"></td>
    <td align="center"><img src="doc/Ilustraciones/airship_prueba_manual_envio_y_recepcion_entre_dos_dispositivos_receive.png" alt="Resumen de elementos guardados" width="210"></td>
  </tr>
</table>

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

## Servicios, recursos y licencias

### Configuración de servicios (Firebase opcional)

Las transferencias en red local funcionan sin cuenta ni acceso a internet. Para habilitar el inicio de sesión, el directorio público por `USER_NAME_ID` y la sincronización de contactos de confianza entre dispositivos se utiliza **Firebase**:

1. Crea un proyecto en Firebase Console y activa **Authentication** (proveedor *Correo electrónico y contraseña*) y **Cloud Firestore**.
2. Despliega las reglas de seguridad de [`firestore.rules`](firestore.rules), que restringen `users/{uid}`, `trustedContacts` y `devices` a su propietario y prohíben el listado completo de `peerDirectory`.
3. Registra las aplicaciones con el identificador **`com.skdvcsm.airship`** para Android y para iOS, y coloca los archivos descargados en sus rutas locales (ambas rutas están incluidas en `.gitignore` para no subir credenciales reales al repositorio):
   - **Android**: `src/android/app/google-services.json`
   - **iOS**: `src/ios/GoogleService-Info.plist` (en iOS también se integra `FirebaseAppCheck`, usando `AppCheckDebugProviderFactory` en depuración y `AppAttestProvider` en producción).

Plantillas de ejemplo sin credenciales reales:

<details>
<summary>Ejemplo de <code>src/android/app/google-services.json</code> (sustituir por los valores del proyecto)</summary>

```json
{
  "project_info": {
    "project_number": "000000000000",
    "project_id": "tu-proyecto-airship",
    "storage_bucket": "tu-proyecto-airship.firebasestorage.app"
  },
  "client": [
    {
      "client_info": {
        "mobilesdk_app_id": "1:000000000000:android:0000000000000000000000",
        "android_client_info": {
          "package_name": "com.skdvcsm.airship"
        }
      },
      "oauth_client": [],
      "api_key": [
        {
          "current_key": "REEMPLAZAR_POR_API_KEY_ANDROID"
        }
      ],
      "services": {
        "appinvite_service": {
          "other_platform_oauth_client": []
        }
      }
    }
  ],
  "configuration_version": "1"
}
```

</details>

<details>
<summary>Ejemplo de <code>src/ios/GoogleService-Info.plist</code> (sustituir por los valores del proyecto)</summary>

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>API_KEY</key>
	<string>REEMPLAZAR_POR_API_KEY_IOS</string>
	<key>GCM_SENDER_ID</key>
	<string>000000000000</string>
	<key>PLIST_VERSION</key>
	<string>1</string>
	<key>BUNDLE_ID</key>
	<string>com.skdvcsm.airship</string>
	<key>PROJECT_ID</key>
	<string>tu-proyecto-airship</string>
	<key>STORAGE_BUCKET</key>
	<string>tu-proyecto-airship.firebasestorage.app</string>
	<key>IS_ADS_ENABLED</key>
	<false/>
	<key>IS_ANALYTICS_ENABLED</key>
	<false/>
	<key>IS_APPINVITE_ENABLED</key>
	<true/>
	<key>IS_GCM_ENABLED</key>
	<true/>
	<key>IS_SIGNIN_ENABLED</key>
	<true/>
	<key>GOOGLE_APP_ID</key>
	<string>1:000000000000:ios:0000000000000000000000</string>
</dict>
</plist>
```

</details>

### Librerías, dependencias y recursos gráficos

| Componente | Librerías y herramientas principales (versión) | Licencia / Origen |
| --- | --- | --- |
| **Núcleo Rust (`Cargo.toml`)** | `serde` (`1`), `serde_json` (`1`), `sha2` (`0.10`), `ed25519-dalek` (`2`), `rand` (`0.8`), `uuid` (`1`), `uniffi` (`0.28`) | MIT / Apache-2.0 (`AirShip Core` bajo licencia dual MIT o Apache-2.0) |
| **Cliente iOS (`AirShip.xcodeproj` / `Package.swift`)** | `firebase-ios-sdk` (`>= 13.2.0`: `FirebaseCore`, `FirebaseAuth`, `FirebaseAuthCombine-Community`, `FirebaseFirestore`, `FirebaseInstallations`, `FirebaseRemoteConfig`, `FirebaseAppCheck`), además de frameworks del sistema (`SwiftUI`, `Network`, `dnssd`, `PhotosUI`, `AVFoundation`) | `firebase-ios-sdk` bajo Apache-2.0; frameworks propietarios de Apple SDK |
| **Cliente Android (`libs.versions.toml`)** | Jetpack Compose (`1.12.1`), Material 3 (`1.3.1`), Material Icons Extended (`1.7.8`), AndroidX Core/Lifecycle/Activity (`1.15.0` / `2.8.7` / `1.10.0`), `kotlinx-coroutines` (`1.10.1`), Firebase BOM (`33.12.0`: `firebase-auth`, `firebase-firestore`), `jna` (`5.15.0`), `junit` (`4.13.2`) | Apache-2.0 (JUnit bajo EPL-1.0) |
| **Recursos gráficos** | Icono `doc/app_icon.png` y logotipo vectorial del dirigible (`BlimpLogo`); diagramas y capturas en `doc/Ilustraciones/`; iconos de interfaz nativos y emblema institucional ULPGC/EII en la portada de la memoria | Creación propia (icono y diagramas); SF Symbols (Apple) y Material Symbols / Icons (Google, Apache-2.0); logotipo oficial ULPGC/EII |

## Reparto de tareas

El desarrollo del proyecto se organizó repartiendo las implementaciones nativas por plataforma y trabajando de manera conjunta sobre el núcleo compartido:

- **Félix Miguel Velásquez**: implementación del cliente nativo de **iOS** en `src/ios/` (interfaz en SwiftUI, adaptadores Bonjour con `dnssd`, monitorización con `NWPathMonitor`, gestión de tareas en segundo plano, integración con Firebase iOS SDK y batería de pruebas XCTest) y colaboración en el núcleo compartido en Rust.
- **Cristina Santana Martín**: implementación del cliente nativo de **Android** en `src/android/` (interfaz en Jetpack Compose y Material 3, adaptadores `NsdManager` y `MulticastLock`, servicio en primer plano, exportación con `MediaStore`, integración con Firebase Android SDK y batería de pruebas JUnit) y colaboración en el núcleo compartido en Rust.
- **Trabajo conjunto**: diseño de la arquitectura limpia simétrica en 5 capas, implementación del núcleo compartido en **Rust** (`src/core/`: identidad Ed25519, almacenamiento atómico, evaluación de confianza, protocolo TCP por tramas y capa UniFFI), diseño visual compartido, pruebas cruzadas entre dispositivos reales y elaboración de la memoria del proyecto.

## Licencia

El workspace de Rust declara licencia dual **MIT o Apache-2.0** (`Cargo.toml`).
