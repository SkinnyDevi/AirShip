#!/usr/bin/env bash
set -euo pipefail

export PATH="${HOME}/.cargo/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

JNI_LIBS_OUTPUT="${REPO_ROOT}/src/android/app/src/main/jniLibs"
GENERATED_KOTLIN_DIR="${REPO_ROOT}/src/android/core/bindings/generated"
BINDINGS_ONLY=false

if [ "${1:-}" = "--bindings-only" ]; then
  BINDINGS_ONLY=true
fi

if ! command -v cargo >/dev/null 2>&1; then
  echo "Error: cargo is not installed. Install Rust via https://rustup.rs first." >&2
  exit 1
fi

if [ "${BINDINGS_ONLY}" = false ]; then
  if ! command -v cargo-ndk >/dev/null 2>&1; then
    echo "Error: cargo-ndk is not installed. Run: cargo install cargo-ndk" >&2
    exit 1
  fi

  if [ -z "${ANDROID_NDK_HOME:-}" ]; then
    for candidate_sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "${HOME}/Android/Sdk" "${HOME}/Library/Android/sdk"; do
      if [ -n "${candidate_sdk}" ] && [ -d "${candidate_sdk}/ndk" ]; then
        latest_ndk="$(ls -1 "${candidate_sdk}/ndk" | sort -V | tail -n 1 || true)"
        if [ -n "${latest_ndk}" ] && [ -d "${candidate_sdk}/ndk/${latest_ndk}" ]; then
          export ANDROID_NDK_HOME="${candidate_sdk}/ndk/${latest_ndk}"
          break
        fi
      fi
    done
  fi

  if [ -z "${ANDROID_NDK_HOME:-}" ] || [ ! -d "${ANDROID_NDK_HOME}" ]; then
    echo "Error: ANDROID_NDK_HOME is not set and no NDK was found in Android SDK." >&2
    echo "Install Android NDK (Side by side) via Android Studio SDK Manager and retry." >&2
    exit 1
  fi

  echo "Using ANDROID_NDK_HOME=${ANDROID_NDK_HOME}"
  echo "Building libairship_ffi.so for arm64-v8a, armeabi-v7a, and x86_64..."
  rm -rf "${JNI_LIBS_OUTPUT}"
  mkdir -p "${JNI_LIBS_OUTPUT}"

  cargo ndk \
    -t arm64-v8a \
    -t armeabi-v7a \
    -t x86_64 \
    -o "${JNI_LIBS_OUTPUT}" \
    build --release -p airship-ffi --lib
fi

echo "Building host airship-ffi library for uniffi-bindgen..."
cargo build --release -p airship-ffi --lib

case "$(uname -s)" in
  Darwin)
    HOST_LIB_PATH="${REPO_ROOT}/target/release/libairship_ffi.dylib"
    ;;
  Linux)
    HOST_LIB_PATH="${REPO_ROOT}/target/release/libairship_ffi.so"
    ;;
  *)
    HOST_LIB_PATH="${REPO_ROOT}/target/release/airship_ffi.dll"
    ;;
esac

if [ ! -f "${HOST_LIB_PATH}" ]; then
  echo "Error: Host library not found at ${HOST_LIB_PATH}" >&2
  exit 1
fi

echo "Generating UniFFI Kotlin bindings into ${GENERATED_KOTLIN_DIR}..."
rm -rf "${GENERATED_KOTLIN_DIR}"
mkdir -p "${GENERATED_KOTLIN_DIR}"

cargo run --release -p airship-ffi --features bindgen-cli --bin uniffi-bindgen -- generate \
  --library "${HOST_LIB_PATH}" \
  --language kotlin \
  --out-dir "${GENERATED_KOTLIN_DIR}"

echo "Done! Generated Kotlin bindings at ${GENERATED_KOTLIN_DIR} and native libraries at ${JNI_LIBS_OUTPUT}."
