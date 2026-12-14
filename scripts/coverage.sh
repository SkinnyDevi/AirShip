#!/usr/bin/env bash
set -euo pipefail

export PATH="${HOME}/.cargo/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

RUN_RUST=false
RUN_IOS=false
RUN_ANDROID=false
OPEN_REPORT=false
OUT_DIR="${REPO_ROOT}/coverage"

usage() {
  cat <<'EOF'
Usage: ./scripts/coverage.sh [OPTIONS]

Runs tests with coverage across Rust Core, iOS (Swift), and Android (Kotlin),
then merges them into a unified HTML dashboard, Markdown summary, and LCOV file.

Options:
  --rust           Run Rust Core coverage only (combinable with other stack flags)
  --ios            Run iOS Swift coverage only (combinable with other stack flags)
  --android        Run Android Kotlin coverage only (combinable with other stack flags)
  --output <dir>   Output directory (default: ./coverage)
  --open           Open <output>/index.html in the default browser when finished
  -h, --help       Show this help message and exit
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --rust)
      RUN_RUST=true
      shift
      ;;
    --ios)
      RUN_IOS=true
      shift
      ;;
    --android)
      RUN_ANDROID=true
      shift
      ;;
    --output)
      if [ "$#" -lt 2 ]; then
        echo "Error: --output requires a directory argument." >&2
        exit 1
      fi
      OUT_DIR="$2"
      shift 2
      ;;
    --open)
      OPEN_REPORT=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [ "${RUN_RUST}" = false ] && [ "${RUN_IOS}" = false ] && [ "${RUN_ANDROID}" = false ]; then
  RUN_RUST=true
  RUN_IOS=true
  RUN_ANDROID=true
fi

RAW_DIR="${OUT_DIR}/raw"
mkdir -p "${RAW_DIR}"

MERGE_ARGS=(--repo-root "${REPO_ROOT}" --out-dir "${OUT_DIR}")

run_rust_coverage() {
  echo "==> [1/3] Running Rust Core coverage..."
  local rust_lcov="${RAW_DIR}/rust.lcov"

  if command -v cargo-llvm-cov >/dev/null 2>&1; then
    cargo llvm-cov --workspace --lcov --output-path "${rust_lcov}"
    MERGE_ARGS+=(--rust-lcov "${rust_lcov}")
    return
  fi

  local host_target
  local llvm_tools_bin
  host_target="$(rustc -vV | awk '/^host:/ {print $2}')"
  llvm_tools_bin="$(rustc --print sysroot)/lib/rustlib/${host_target}/bin"

  if [ ! -x "${llvm_tools_bin}/llvm-profdata" ] || [ ! -x "${llvm_tools_bin}/llvm-cov" ]; then
    echo "Error: Rust llvm-tools not found in ${llvm_tools_bin}." >&2
    echo "Install them with: rustup component add llvm-tools-preview" >&2
    exit 1
  fi

  rm -f "${RAW_DIR}"/rust-*.profraw "${RAW_DIR}/rust.profdata" "${rust_lcov}"

  local cov_target_dir="${REPO_ROOT}/target/coverage"
  CARGO_INCREMENTAL=0 \
  RUSTFLAGS="-C instrument-coverage" \
  LLVM_PROFILE_FILE="${RAW_DIR}/rust-%p-%m.profraw" \
    cargo test --workspace --target-dir "${cov_target_dir}"

  local profraw_files=()
  while IFS= read -r -d '' f; do
    profraw_files+=("$f")
  done < <(find "${RAW_DIR}" -maxdepth 1 -name 'rust-*.profraw' -print0)

  if [ "${#profraw_files[@]}" -eq 0 ]; then
    echo "Error: No Rust .profraw files generated." >&2
    exit 1
  fi

  "${llvm_tools_bin}/llvm-profdata" merge -sparse "${profraw_files[@]}" -o "${RAW_DIR}/rust.profdata"

  local rust_bins=()
  while IFS= read -r bin_path; do
    if [ -n "${bin_path}" ] && [ -x "${bin_path}" ]; then
      rust_bins+=("${bin_path}")
    fi
  done < <(
    CARGO_INCREMENTAL=0 \
    RUSTFLAGS="-C instrument-coverage" \
      cargo test --workspace --no-run --message-format=json --target-dir "${cov_target_dir}" \
      | python3 -c '
import json, sys
seen = set()
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    try:
        obj = json.loads(line)
    except json.JSONDecodeError:
        continue
    exe = obj.get("executable")
    if exe and exe not in seen:
        seen.add(exe)
        print(exe)
'
  )

  if [ "${#rust_bins[@]}" -eq 0 ]; then
    echo "Error: Could not locate compiled Rust test binaries." >&2
    exit 1
  fi

  local cov_args=("${rust_bins[0]}")
  for ((i = 1; i < ${#rust_bins[@]}; i++)); do
    cov_args+=(--object "${rust_bins[$i]}")
  done

  "${llvm_tools_bin}/llvm-cov" export \
    --format=lcov \
    --instr-profile="${RAW_DIR}/rust.profdata" \
    --ignore-filename-regex='(/\.cargo/|/rustc/|/tests/|/target/)' \
    "${cov_args[@]}" > "${rust_lcov}"

  MERGE_ARGS+=(--rust-lcov "${rust_lcov}")
}

run_ios_coverage() {
  echo "==> [2/3] Running iOS (Swift) coverage..."
  local ios_dir="${REPO_ROOT}/src/ios"
  local ios_lcov="${RAW_DIR}/ios.lcov"

  if ! xcodebuild -version >/dev/null 2>&1; then
    if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
      export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    fi
  fi

  (
    cd "${ios_dir}"
    swift test --build-system swiftbuild --no-parallel --enable-code-coverage
  )

  local codecov_json
  codecov_json="$(cd "${ios_dir}" && swift test --build-system swiftbuild --show-codecov-path)"
  local codecov_dir
  codecov_dir="$(dirname "${codecov_json}")"
  local profdata="${codecov_dir}/default.profdata"
  local products_dir
  products_dir="$(dirname "${codecov_dir}")"

  local ios_bins=()
  local target_names=(
    "DomainTests"
    "CoreBridgeTests"
    "TransferFeatureTests"
    "TrustListFeatureTests"
    "SettingsFeatureTests"
    "AuthFeatureTests"
  )
  for tname in "${target_names[@]}"; do
    local candidate="${products_dir}/${tname}.xctest/Contents/MacOS/${tname}"
    if [ -x "${candidate}" ]; then
      ios_bins+=("${candidate}")
    fi
  done

  if [ -f "${profdata}" ] && [ "${#ios_bins[@]}" -gt 0 ]; then
    local cov_args=("${ios_bins[0]}")
    for ((i = 1; i < ${#ios_bins[@]}; i++)); do
      cov_args+=(--object "${ios_bins[$i]}")
    done

    xcrun llvm-cov export \
      -format=lcov \
      --instr-profile="${profdata}" \
      --ignore-filename-regex='(\.build/|/Tests/|/CoreBridge/Generated/|/CoreBridge/Native/|/XcodeDefault\.xctoolchain/)' \
      "${cov_args[@]}" > "${ios_lcov}"
    MERGE_ARGS+=(--ios-lcov "${ios_lcov}")
  elif [ -f "${codecov_json}" ]; then
    cp "${codecov_json}" "${RAW_DIR}/ios-codecov.json"
    MERGE_ARGS+=(--ios-json "${RAW_DIR}/ios-codecov.json")
  else
    echo "Error: Could not find iOS profdata or codecov JSON." >&2
    exit 1
  fi
}

run_android_coverage() {
  echo "==> [3/3] Running Android (Kotlin) coverage..."
  local android_dir="${REPO_ROOT}/src/android"
  local android_xml="${RAW_DIR}/android-jacoco.xml"

  if [ ! -d "${android_dir}/core/bindings/generated" ] || [ -z "$(ls -A "${android_dir}/core/bindings/generated" 2>/dev/null || true)" ]; then
    "${SCRIPT_DIR}/build-android-rust.sh" --bindings-only
  fi

  (
    cd "${android_dir}"
    ./gradlew createDebugUnitTestCoverageReport --stacktrace
  )

  local generated_xml="${android_dir}/app/build/reports/coverage/test/debug/report.xml"
  if [ ! -f "${generated_xml}" ]; then
    echo "Error: Expected Android JaCoCo XML at ${generated_xml} was not found." >&2
    exit 1
  fi

  cp "${generated_xml}" "${android_xml}"
  MERGE_ARGS+=(--android-jacoco "${android_xml}")
}

if [ "${RUN_RUST}" = true ]; then
  run_rust_coverage
fi

if [ "${RUN_IOS}" = true ]; then
  run_ios_coverage
fi

if [ "${RUN_ANDROID}" = true ]; then
  run_android_coverage
fi

echo "==> Merging unified coverage report..."
python3 "${SCRIPT_DIR}/merge-coverage.py" "${MERGE_ARGS[@]}"

if [ "${OPEN_REPORT}" = true ] && command -v open >/dev/null 2>&1; then
  open "${OUT_DIR}/index.html"
fi
