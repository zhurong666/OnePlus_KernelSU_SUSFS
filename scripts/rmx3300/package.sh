#!/usr/bin/env bash
set -euo pipefail

# Package kernel Image, Image.gz, .config, build.log, build-info.txt,
# AnyKernel3 flashable ZIP, and SHA256SUMS.

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
OUT_ARTIFACTS="${OUT_ARTIFACTS:-$REPO_ROOT/dist}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"
LTO_MODE="${LTO_MODE:-thin}"
MANIFEST_PATH="${MANIFEST_PATH:-$REPO_ROOT/manifests/a15/rmx3300_a15_5.10.226.xml}"

COMMON_DIR="$WORK_DIR/kernel_platform/common"
OUT_DIR="$COMMON_DIR/out"
AK3_DIR="$WORK_DIR/AnyKernel3"
META_DIR="$WORK_DIR/meta"

rm -rf "$OUT_ARTIFACTS"
mkdir -p "$OUT_ARTIFACTS"

cp "$OUT_DIR/arch/arm64/boot/Image" "$OUT_ARTIFACTS/Image"
cp "$OUT_DIR/arch/arm64/boot/Image.gz" "$OUT_ARTIFACTS/Image.gz"
cp "$OUT_DIR/.config" "$OUT_ARTIFACTS/kernel.config"
cp "$OUT_DIR/build.log" "$OUT_ARTIFACTS/build.log"

# Read recorded metadata
# shellcheck source=/dev/null
source "$META_DIR/toolchain.env"
BUILD_TS=$(cat "$META_DIR/build_timestamp.txt" 2>/dev/null || date -u)
BUILD_SECS=$(cat "$META_DIR/build_seconds.txt" 2>/dev/null || echo "0")
KERNEL_UNAME=$(cat "$META_DIR/kernel_uname.txt" 2>/dev/null || echo "unknown")
KSU_COMMIT=$(cat "$META_DIR/ksu_commit.txt" 2>/dev/null || echo "none")
KSU_VER=$(cat "$META_DIR/ksu_version.txt" 2>/dev/null || echo "none")
SUSFS_COMMIT=$(cat "$META_DIR/susfs_commit.txt" 2>/dev/null || echo "none")
SUSFS_VER=$(cat "$META_DIR/susfs_version.txt" 2>/dev/null || echo "none")
KERNEL_COMMIT=$(python3 - "$MANIFEST_PATH" <<'PY'
import sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
for p in root.findall("project"):
    if "android_kernel_common_oneplus_sm8450" in p.get("name", ""):
        print(p.get("revision", "unknown"))
        break
PY
)

{
  echo "Device: Realme GT 2 Pro (RMX3300 / RE547F)"
  echo "Target System: realme UI 6.0 / Android 15 (RMX3300_15.0.0.1410)"
  echo "Build Stage: $BUILD_STAGE"
  echo "LTO Mode: $LTO_MODE"
  echo "Kernel Version: 5.10.226 (android12-5.10, KMI_GENERATION=9)"
  echo "Kernel Uname: $KERNEL_UNAME"
  echo "Kernel Source Commit: $KERNEL_COMMIT"
  echo "KernelSU-Next Version: $KSU_VER"
  echo "KernelSU-Next Commit: $KSU_COMMIT"
  echo "SUSFS Version: $SUSFS_VER"
  echo "SUSFS Commit: $SUSFS_COMMIT"
  echo "Clang Version: $CLANG_VERSION"
  echo "LLVM/LLD Version: $LLD_VERSION"
  echo "GNU Make Version: $MAKE_VERSION"
  echo "Python Version: $PYTHON_VERSION"
  echo "Host OS: $HOST_OS"
  echo "Build Timestamp: $BUILD_TS"
  echo "Build Duration (s): $BUILD_SECS"
} > "$OUT_ARTIFACTS/build-info.txt"

# Build AnyKernel3 ZIP
if [ -d "$AK3_DIR" ]; then
  rm -f "$AK3_DIR/Image" "$AK3_DIR/Image.gz" "$AK3_DIR/anykernel.sh"
  cp "$REPO_ROOT/anykernel3/rmx3300_anykernel.sh" "$AK3_DIR/anykernel.sh"
  chmod +x "$AK3_DIR/anykernel.sh"
  cp "$OUT_ARTIFACTS/Image" "$AK3_DIR/Image"
  cp "$OUT_ARTIFACTS/build-info.txt" "$AK3_DIR/build-info.txt"

  case "$BUILD_STAGE" in
    baseline)
      ZIP_NAME="RMX3300-A15-5.10.226-baseline.zip"
      ;;
    kernelsu)
      ZIP_NAME="RMX3300-A15-5.10.226-KernelSU-Next-${KSU_VER}.zip"
      ;;
    susfs)
      ZIP_NAME="RMX3300-A15-5.10.226-KernelSU-Next-${KSU_VER}-SUSFS-${SUSFS_VER}.zip"
      ;;
  esac

  pushd "$AK3_DIR" >/dev/null
  zip -r9 "$OUT_ARTIFACTS/$ZIP_NAME" ./* -x "*.git*" -x "README.md"
  popd >/dev/null
  echo "$ZIP_NAME" > "$META_DIR/zip_name.txt"
fi

pushd "$OUT_ARTIFACTS" >/dev/null
sha256sum ./* > SHA256SUMS
echo "=== [package] Generated Artifacts ==="
ls -lh
echo "=== [package] SHA256SUMS ==="
cat SHA256SUMS
popd >/dev/null
