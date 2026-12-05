<div align="center">
  <img src="src/ios/Resources/Assets.xcassets/AppIcon.appiconset/1024.png" alt="Icono de AirShip" width="144">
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
- Rust estable con soporte para la edición 2024.
- Android Studio, Android SDK Platform 37 y JDK 25 para Android.
- Xcode compatible con iOS 26 y Swift 6.2 para iOS.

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

Abre `src/ios/AirShip.xcodeproj` en Xcode, selecciona el esquema `AirShip` y elige un simulador o dispositivo compatible. Pulsa **Run** para compilar e iniciar la aplicación.

Para compilar y ejecutar las pruebas del paquete Swift desde la terminal:

```bash
cd src/ios
swift build
swift test
```

## Guía para desarrolladores

### Arquitectura del repositorio

El repositorio separa el núcleo compartido de los clientes nativos:

```text
AirShip/
├── .github/workflows/       # Integración continua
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
| `crypto` | Identidad local y operaciones relacionadas con claves y huellas. |
| `storage` | Abstracciones y motor de almacenamiento para datos de la aplicación. |
| `network` | Descubrimiento de dispositivos, conexiones TCP y transferencia mediante el protocolo de AirShip. |
| `ffi` | Controlador y modelos que conectan los crates del núcleo con las aplicaciones cliente. |

Comandos de validación:

```bash
cargo fmt --all -- --check
cargo clippy --workspace -- -D warnings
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

El cliente iOS está organizado como un paquete Swift y un proyecto Xcode. `CoreBridge` define la comunicación con los servicios de red y transferencia; `Features` agrupa las funcionalidades de inicio, envío, recepción, lista de confianza y ajustes; `Components` contiene los elementos reutilizables de SwiftUI.

Las pantallas se apoyan en modelos de vista y en un protocolo de puente para separar la interfaz del servicio concreto. El paquete se define en `src/ios/Package.swift` y sus pruebas están en `src/ios/Tests`.

Validación del paquete:

```bash
cd src/ios
swift build
swift test
```

### Flujos de GitHub Actions

Los workflows de `.github/workflows` ejecutan comprobaciones en las ramas indicadas:

| Workflow | Rama(s) | Comprobaciones |
| --- | --- | --- |
| `core-test.yml` | `develop`, `master` | Formato Rust, Clippy y pruebas del workspace. |
| `android-test.yml` | `develop`, `master` | Pruebas unitarias Android y generación del APK de depuración. |
| `ios-test.yml` | `master` | Compilación y pruebas Swift, además de compilación del proyecto para el simulador iOS. |

## Licencia

El manifiesto del workspace Rust declara licencia dual **MIT o Apache-2.0** para sus crates.
