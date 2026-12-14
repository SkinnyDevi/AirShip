# Núcleo de AirShip (`src/core`)

Núcleo compartido de AirShip escrito en **Rust** (edición `2024`, `v0.1.0`, licencia dual `MIT OR Apache-2.0`). Centraliza la identidad criptográfica del dispositivo, la evaluación de confianza, la persistencia local atómica y la transferencia P2P sobre TCP con tramas, exponiendo una API segura entre hilos para Swift (iOS/macOS) y Kotlin (Android) mediante **UniFFI 0.28**.

## Cómo funciona

`src/core` mantiene todas las operaciones de sockets de bajo nivel, criptografía y persistencia en disco fuera de los hilos principales de cada plataforma y sin pausas de recolector de basura. El motor funciona intencionadamente **sin runtime asíncrono propio**: la concurrencia se resuelve con hilos de `std::thread`, canales `mpsc`, banderas atómicas e intervalos fijos de sondeo (`25 ms` para aceptar conexiones, `50 ms` para sondear tramas y `10 s` de tiempo máximo de lectura/escritura en sockets), de modo que cada plataforma puede envolver las llamadas desde sus propias colas o dispatchers en segundo plano.

### Arquitectura del workspace

Declarado en el manifiesto raíz [`Cargo.toml`](../../Cargo.toml), el workspace agrupa seis crates ordenados en un grafo de dependencias estrictamente ascendente:

```text
primitives -> domain -> crypto -> storage -> network -> ffi
```

| Crate | Responsabilidad |
| --- | --- |
| **`primitives`** | Tipos base (`ByteBuffer`, `CryptoHash` hexadecimal SHA-256 de 64 caracteres, `PeerId`), utilidades hexadecimales, constantes compartidas y errores tipados (`AirShipError`). |
| **`domain`** | `PeerEntity`, `PackageManifest` y `DefaultTrustEvaluator` (rechaza manifiestos vacíos con `EmptyPayload`; devuelve HTTP `200` `AutoDownloadDirectly` para pares de confianza y `202` `RequireManualApproval` en caso contrario). |
| **`crypto`** | `Ed25519IdentityGenerator` (`ed25519-dalek` + `OsRng`), `FileDeviceIdentityStore` (`identity.json`), el generador determinista `MockIdentityKeyGenerator` para pruebas y la derivación de `USER_NAME_ID` (`USER_` + los 8 primeros dígitos hexadecimales en mayúsculas del SHA-256 de la clave pública). |
| **`storage`** | Contratos segregados (`TrustReadStore`, `TrustWriteStore`, `TransferLogReadStore`, `TransferLogWriteStore`), `FileStorageEngine` (`peers.json`, `transfer_logs.json`) con `RwLock` y escritura atómica mediante temporal `.tmp` + `fs::rename`, valores por defecto retrocompatibles para JSON heredados e `InMemoryStorageEngine`. |
| **`network`** | Códec binario TCP (`0x01`–`0x09`, cabecera de 5 bytes big-endian, carga útil máxima de 1 MiB por trama, JSON en camelCase), `TcpTransferClient` (bloques de `65 536` bytes desde archivo, texto, bytes o flujo), `TcpPackageReceiver` (sesión activa única, temporales `.airship_part_<uuid>` con verificación incremental SHA-256 y de tamaño), metadatos mDNS (`_airship._tcp.local.`, puerto TCP por defecto `53318`) y dobles de prueba de red. |
| **`ffi`** | Controlador seguro entre hilos `AirShipCoreController` (`Arc`, `Mutex`, `AtomicBool`) exportado mediante macros UniFFI, `StorageTrustPolicy` (exige sesión autenticada más par y huella coincidentes para autorizar `200`; si no, `202`), errores tipados `FfiAirShipError`, callbacks de progreso y llegada (`FfiTransferProgressCallback`, `FfiIncomingEventCallback`) y el binario opcional `uniffi-bindgen` (`bindgen-cli`). |

> **Nota sobre el registro de transferencias**: `TransferLogReadStore` / `TransferLogWriteStore` y `transfer_logs.json` están implementados y probados en `storage`, aunque `AirShipCoreController` todavía no invoca el registro automático de transferencias en producción.

### Ficheros de persistencia local

`AirShipCoreController` guarda todo el estado local del núcleo dentro del directorio de almacenamiento indicado por cada cliente (`identity.json`, `peers.json` y `transfer_logs.json`), serializados en JSON camelCase mediante reemplazo atómico de ficheros temporales. Las claves privadas (`secretKeyHex`) nunca abandonan el dispositivo.

## Requisitos

- **Toolchain de Rust**: edición `2024` (`rustc >= 1.85`) con `clippy` y `rustfmt`.
- **Compilación cruzada (para artefactos móviles)**:
  - **iOS**: `rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin` (opcional `x86_64-apple-ios` y Xcode).
  - **Android**: `rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`, Android NDK y `cargo-ndk` (o usar `--bindings-only` para generar únicamente los enlaces Kotlin sin NDK).

## Compilación y verificación

Ejecuta los comandos de Cargo desde la raíz del repositorio o directamente dentro de `src/core/`:

```bash
# Compilar todos los crates del workspace
cargo build --workspace

# Compilar los artefactos FFI en modo release (lib, staticlib, cdylib)
cargo build --release -p airship-ffi

# Comprobar formato, análisis estático (avisos como errores) y ejecutar las 26 pruebas
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
```

### Generación de enlaces y artefactos móviles

Desde la raíz del repositorio:

```bash
# iOS: compila AirShipCoreFFI.xcframework y genera los enlaces Swift de UniFFI
./scripts/build-ios-rust.sh

# Android: compila jniLibs (.so) y genera los enlaces Kotlin de UniFFI (o --bindings-only solo para Kotlin)
./scripts/build-android-rust.sh
```
