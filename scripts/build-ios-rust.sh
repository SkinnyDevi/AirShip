#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

if ! xcodebuild -version >/dev/null 2>&1; then
  if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi
fi

GENERATED_SWIFT_DIR="${REPO_ROOT}/src/ios/CoreBridge/Generated"
HEADERS_STAGE_DIR="${REPO_ROOT}/target/uniffi-ios-headers"
XCFRAMEWORK_OUTPUT="${REPO_ROOT}/src/ios/Frameworks/AirShipCoreFFI.xcframework"

echo "Building airship-ffi static libraries for Apple targets..."
cargo build --release -p airship-ffi --lib --target aarch64-apple-ios
cargo build --release -p airship-ffi --lib --target aarch64-apple-ios-sim
cargo build --release -p airship-ffi --lib --target aarch64-apple-darwin

SIM_LIB_PATH="${REPO_ROOT}/target/aarch64-apple-ios-sim/release/libairship_ffi.a"
if rustup target list --installed | grep -q "^x86_64-apple-ios$"; then
  echo "Building x86_64-apple-ios simulator slice..."
  cargo build --release -p airship-ffi --lib --target x86_64-apple-ios
  UNIVERSAL_SIM_DIR="${REPO_ROOT}/target/universal-ios-sim/release"
  mkdir -p "${UNIVERSAL_SIM_DIR}"
  SIM_LIB_PATH="${UNIVERSAL_SIM_DIR}/libairship_ffi.a"
  lipo -create \
    "${REPO_ROOT}/target/aarch64-apple-ios-sim/release/libairship_ffi.a" \
    "${REPO_ROOT}/target/x86_64-apple-ios/release/libairship_ffi.a" \
    -output "${SIM_LIB_PATH}"
fi

echo "Generating UniFFI Swift bindings..."
rm -rf "${GENERATED_SWIFT_DIR}" "${HEADERS_STAGE_DIR}"
mkdir -p "${GENERATED_SWIFT_DIR}" "${HEADERS_STAGE_DIR}"

cargo run --release -p airship-ffi --features bindgen-cli --bin uniffi-bindgen -- generate \
  --library "${REPO_ROOT}/target/aarch64-apple-darwin/release/libairship_ffi.a" \
  --language swift \
  --out-dir "${GENERATED_SWIFT_DIR}"

mv "${GENERATED_SWIFT_DIR}/airship_ffiFFI.h" "${HEADERS_STAGE_DIR}/airship_ffiFFI.h"
mv "${GENERATED_SWIFT_DIR}/airship_ffiFFI.modulemap" "${HEADERS_STAGE_DIR}/module.modulemap"

echo "Packaging AirShipCoreFFI.xcframework..."
rm -rf "${XCFRAMEWORK_OUTPUT}"
mkdir -p "$(dirname "${XCFRAMEWORK_OUTPUT}")"

xcodebuild -create-xcframework \
  -library "${REPO_ROOT}/target/aarch64-apple-ios/release/libairship_ffi.a" -headers "${HEADERS_STAGE_DIR}" \
  -library "${SIM_LIB_PATH}" -headers "${HEADERS_STAGE_DIR}" \
  -library "${REPO_ROOT}/target/aarch64-apple-darwin/release/libairship_ffi.a" -headers "${HEADERS_STAGE_DIR}" \
  -output "${XCFRAMEWORK_OUTPUT}"

echo "Done! Generated Swift bindings at ${GENERATED_SWIFT_DIR} and XCFramework at ${XCFRAMEWORK_OUTPUT}."
