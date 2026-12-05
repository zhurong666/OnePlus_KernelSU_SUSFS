#!/usr/bin/env bash
set -euo pipefail

# Enforce P0 quality checks before packaging.

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"

KERNEL_PLATFORM_DIR="$WORK_DIR/kernel_platform"
COMMON_DIR="$KERNEL_PLATFORM_DIR/common"
OUT_DIR="$COMMON_DIR/out"
IMG="$OUT_DIR/arch/arm64/boot/Image"
IMG_GZ="$OUT_DIR/arch/arm64/boot/Image.gz"
CFG="$OUT_DIR/.config"

echo "=== [verify] Running P0 quality gates (stage=$BUILD_STAGE) ==="

# 1. Zero unresolved patch rejects
if find "$KERNEL_PLATFORM_DIR" -name "*.rej" | grep -q .; then
  echo "ERROR: Found unresolved .rej files in $KERNEL_PLATFORM_DIR!" >&2
  find "$KERNEL_PLATFORM_DIR" -name "*.rej" >&2
  exit 1
fi

# 2. Verify .config matches build stage and stock RMX3300 baseline invariants
[ -f "$CFG" ] || { echo "ERROR: Missing $CFG" >&2; exit 1; }
grep -q '^CONFIG_LOCALVERSION="-android12-9-o"' "$CFG" || {
  echo "ERROR: CONFIG_LOCALVERSION is not -android12-9-o" >&2
  exit 1
}
grep -q '^CONFIG_OPLUS_FEATURE_STORAGE_IO_METRICS=y' "$CFG" || {
  echo "ERROR: CONFIG_OPLUS_FEATURE_STORAGE_IO_METRICS=y missing!" >&2
  exit 1
}
grep -q '^CONFIG_OPLUS_FEATURE_FILE_MONITOR=y' "$CFG" || {
  echo "ERROR: CONFIG_OPLUS_FEATURE_FILE_MONITOR=y missing!" >&2
  exit 1
}

case "$BUILD_STAGE" in
  baseline)
    if grep -q '^CONFIG_KSU=' "$CFG"; then
      echo "ERROR: Baseline build must NOT enable CONFIG_KSU!" >&2
      exit 1
    fi
    ;;
  kernelsu)
    grep -q '^CONFIG_KSU=y' "$CFG" || { echo "ERROR: CONFIG_KSU=y missing!" >&2; exit 1; }
    if grep -q '^CONFIG_KSU_SUSFS=y' "$CFG"; then
      echo "ERROR: kernelsu-only stage must NOT enable CONFIG_KSU_SUSFS!" >&2
      exit 1
    fi
    ;;
  susfs)
    grep -q '^CONFIG_KSU=y' "$CFG" || { echo "ERROR: CONFIG_KSU=y missing!" >&2; exit 1; }
    grep -q '^CONFIG_KSU_SUSFS=y' "$CFG" || { echo "ERROR: CONFIG_KSU_SUSFS=y missing!" >&2; exit 1; }
    [ -f "$COMMON_DIR/fs/susfs.c" ] || { echo "ERROR: fs/susfs.c missing!" >&2; exit 1; }
    [ -f "$COMMON_DIR/include/linux/susfs.h" ] || { echo "ERROR: include/linux/susfs.h missing!" >&2; exit 1; }
    ;;
  *)
    echo "ERROR: Unknown BUILD_STAGE=$BUILD_STAGE" >&2
    exit 1
    ;;
esac

# 3. Verify kernel Image & Image.gz
[ -f "$IMG" ] || { echo "ERROR: Missing Image at $IMG" >&2; exit 1; }
[ -f "$IMG_GZ" ] || { echo "ERROR: Missing Image.gz at $IMG_GZ" >&2; exit 1; }

if ! file "$IMG" | grep -qiE 'ARM64|Aarch64'; then
  echo "ERROR: $IMG is not an ARM64 kernel Image!" >&2
  file "$IMG" >&2
  exit 1
fi

IMG_SIZE=$(stat -c%s "$IMG")
if [ "$IMG_SIZE" -lt 6102400 ]; then
  echo "ERROR: Image size unexpectedly small ($IMG_SIZE bytes)" >&2
  exit 1
fi

KERNEL_UNAME=$(strings "$IMG" | grep -E 'Linux version 5\.10\.226-android12-9-o' | tail -n1 || true)
if [ -z "$KERNEL_UNAME" ]; then
  echo "ERROR: Kernel version string in Image does not match 5.10.226-android12-9-o!" >&2
  strings "$IMG" | grep -E 'Linux version' | tail -n5 >&2 || true
  exit 1
fi

mkdir -p "$WORK_DIR/meta"
echo "$KERNEL_UNAME" > "$WORK_DIR/meta/kernel_uname.txt"

echo "✅ Verified Image ($IMG_SIZE bytes): $KERNEL_UNAME"
echo "=== [verify] All P0 checks passed ==="
