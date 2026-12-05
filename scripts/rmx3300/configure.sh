#!/usr/bin/env bash
set -euo pipefail

# Configure kernel .config from stock gki_defconfig + minimal RMX3300 fragment.

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"
LTO_MODE="${LTO_MODE:-thin}"

KERNEL_PLATFORM_DIR="$WORK_DIR/kernel_platform"
COMMON_DIR="$KERNEL_PLATFORM_DIR/common"
OUT_DIR="$COMMON_DIR/out"
FRAGMENT="$REPO_ROOT/config/rmx3300_baseline.fragment"

CLANG_BIN="$KERNEL_PLATFORM_DIR/prebuilts-master/clang/host/linux-x86/clang-r416183b/bin"
if [ ! -x "$CLANG_BIN/clang" ]; then
  CLANG_BIN="$KERNEL_PLATFORM_DIR/prebuilts-master/clang/host/linux-x86/clang-r416183c/bin"
fi
if [ ! -x "$CLANG_BIN/clang" ]; then
  echo "ERROR: Clang binary not found in prebuilts-master" >&2
  exit 1
fi

export PATH="$CLANG_BIN:$KERNEL_PLATFORM_DIR/prebuilts/kernel-build-tools/linux-x86/bin:$PATH"
export ARCH=arm64
export SUBARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export LLVM=1
export LLVM_IAS=1
export PAHOLE="$KERNEL_PLATFORM_DIR/prebuilts/kernel-build-tools/linux-x86/bin/pahole"
export LD=ld.lld HOSTLD=ld.lld AR=llvm-ar NM=llvm-nm
export OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip

mkdir -p "$OUT_DIR" "$WORK_DIR/meta"
echo "$CLANG_BIN" > "$WORK_DIR/meta/clang_bin.txt"

pushd "$COMMON_DIR" >/dev/null

# Keep git scmversion clean; LOCALVERSION comes from rmx3300_baseline.fragment (-android12-9-o)
: > .scmversion

echo "=== [configure] Generating base gki_defconfig ==="
make O="$OUT_DIR" gki_defconfig

if [ -f "$FRAGMENT" ]; then
  echo "=== [configure] Merging $FRAGMENT ==="
  ./scripts/kconfig/merge_config.sh -m -O "$OUT_DIR" "$OUT_DIR/.config" "$FRAGMENT"
fi

# Configure LTO (stock gki_defconfig uses full; thin is selectable for faster CI iteration)
case "$LTO_MODE" in
  thin) ./scripts/config --file "$OUT_DIR/.config" -d LTO_NONE -d LTO_CLANG_FULL -e LTO_CLANG_THIN ;;
  full) ./scripts/config --file "$OUT_DIR/.config" -d LTO_NONE -d LTO_CLANG_THIN -e LTO_CLANG_FULL ;;
  none) ./scripts/config --file "$OUT_DIR/.config" -d LTO_CLANG_THIN -d LTO_CLANG_FULL -e LTO_NONE ;;
  *) echo "ERROR: Unsupported LTO_MODE=$LTO_MODE (allowed: thin, full, none)" >&2; exit 1 ;;
esac

if [ "$BUILD_STAGE" = "kernelsu" ] || [ "$BUILD_STAGE" = "susfs" ]; then
  echo "=== [configure] Enabling KernelSU-Next config ==="
  ./scripts/config --file "$OUT_DIR/.config" -e KSU
fi

if [ "$BUILD_STAGE" = "susfs" ]; then
  echo "=== [configure] Enabling SUSFS config (matching current Kconfig) ==="
  ./scripts/config --file "$OUT_DIR/.config" \
    -e KSU_SUSFS \
    -e KSU_SUSFS_SUS_PATH \
    -e KSU_SUSFS_SUS_MOUNT \
    -e KSU_SUSFS_SUS_KSTAT \
    -e KSU_SUSFS_SPOOF_UNAME \
    -e KSU_SUSFS_ENABLE_LOG \
    -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
    -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
    -e KSU_SUSFS_OPEN_REDIRECT \
    -e KSU_SUSFS_SUS_MAP \
    -e KSU_SUSFS_PRIORITY_UID_FILTER \
    -d KSU_SUSFS_SUS_OVERLAYFS \
    -d KSU_SUSFS_SUS_SU
fi

make O="$OUT_DIR" olddefconfig

echo "=== [configure] Verifying key .config symbols ==="
grep -E '^(CONFIG_LOCALVERSION|CONFIG_LTO_|CONFIG_CFI_CLANG|CONFIG_SHADOW_CALL_STACK|CONFIG_KASAN|CONFIG_ARM64_PTR_AUTH|CONFIG_ARM64_MTE|CONFIG_KSU|CONFIG_KSU_SUSFS)' "$OUT_DIR/.config" || true

# Guard against silent x86/host Kconfig fallback (KASAN_GENERIC + LTO_NONE + no CFI/SCS)
grep -q '^CONFIG_KASAN_HW_TAGS=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_KASAN_HW_TAGS=y missing (Kconfig probe failed)!" >&2; exit 1; }
if grep -q '^CONFIG_KASAN_GENERIC=y' "$OUT_DIR/.config"; then
  echo "ERROR: CONFIG_KASAN_GENERIC=y enabled! This breaks GKI ABI and stock vendor modules." >&2
  exit 1
fi
grep -q '^CONFIG_SHADOW_CALL_STACK=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_SHADOW_CALL_STACK=y missing!" >&2; exit 1; }
grep -q '^CONFIG_ARM64_PTR_AUTH=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_ARM64_PTR_AUTH=y missing!" >&2; exit 1; }
grep -q '^CONFIG_ARM64_MTE=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_ARM64_MTE=y missing!" >&2; exit 1; }
if [ "$LTO_MODE" = "thin" ]; then
  grep -q '^CONFIG_LTO_CLANG_THIN=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_LTO_CLANG_THIN=y missing!" >&2; exit 1; }
  grep -q '^CONFIG_CFI_CLANG=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_CFI_CLANG=y missing!" >&2; exit 1; }
elif [ "$LTO_MODE" = "full" ]; then
  grep -q '^CONFIG_LTO_CLANG_FULL=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_LTO_CLANG_FULL=y missing!" >&2; exit 1; }
  grep -q '^CONFIG_CFI_CLANG=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_CFI_CLANG=y missing!" >&2; exit 1; }
fi

if [ "$BUILD_STAGE" = "kernelsu" ] || [ "$BUILD_STAGE" = "susfs" ]; then
  grep -q '^CONFIG_KSU=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_KSU=y missing in .config!" >&2; exit 1; }
fi
if [ "$BUILD_STAGE" = "susfs" ]; then
  grep -q '^CONFIG_KSU_SUSFS=y' "$OUT_DIR/.config" || { echo "ERROR: CONFIG_KSU_SUSFS=y missing in .config!" >&2; exit 1; }
fi

popd >/dev/null
echo "=== [configure] Completed ==="
