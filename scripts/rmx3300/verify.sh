#!/usr/bin/env bash
set -euo pipefail

# Enforce P0 quality checks before packaging.

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"
LTO_MODE="${LTO_MODE:-thin}"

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
grep -q '^CONFIG_KASAN_HW_TAGS=y' "$CFG" || {
  echo "ERROR: CONFIG_KASAN_HW_TAGS=y missing (stock GKI uses HW_TAGS, not KASAN_GENERIC)!" >&2
  exit 1
}
if grep -q '^CONFIG_KASAN_GENERIC=y' "$CFG"; then
  echo "ERROR: CONFIG_KASAN_GENERIC=y is enabled! This breaks GKI ABI and vendor modules." >&2
  exit 1
fi
grep -q '^CONFIG_SHADOW_CALL_STACK=y' "$CFG" || {
  echo "ERROR: CONFIG_SHADOW_CALL_STACK=y missing!" >&2
  exit 1
}
grep -q '^CONFIG_ARM64_PTR_AUTH=y' "$CFG" || {
  echo "ERROR: CONFIG_ARM64_PTR_AUTH=y missing!" >&2
  exit 1
}
grep -q '^CONFIG_ARM64_MTE=y' "$CFG" || {
  echo "ERROR: CONFIG_ARM64_MTE=y missing!" >&2
  exit 1
}
if [ "$LTO_MODE" != "none" ]; then
  grep -q '^CONFIG_LTO_CLANG=y' "$CFG" || { echo "ERROR: CONFIG_LTO_CLANG=y missing!" >&2; exit 1; }
  grep -q '^CONFIG_CFI_CLANG=y' "$CFG" || { echo "ERROR: CONFIG_CFI_CLANG=y missing!" >&2; exit 1; }
  grep -q '^CONFIG_CFI_CLANG_SHADOW=y' "$CFG" || { echo "ERROR: CONFIG_CFI_CLANG_SHADOW=y missing!" >&2; exit 1; }
fi

if [ -f "$OUT_DIR/build.log" ]; then
  if grep -qE 'Restart config\.\.\.|Error in reading or end of file\.|Detected assembler with broken \.inst' "$OUT_DIR/build.log"; then
    echo "ERROR: build.log shows Kconfig restart/EOF or broken assembler probe!" >&2
    grep -nE 'Restart config\.\.\.|Error in reading or end of file\.|Detected assembler with broken \.inst' "$OUT_DIR/build.log" | head -n 10 >&2
    exit 1
  fi
fi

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
