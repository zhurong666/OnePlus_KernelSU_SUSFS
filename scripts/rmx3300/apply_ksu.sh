#!/usr/bin/env bash
set -euo pipefail

# Integrate pinned KernelSU-Next into kernel_platform/common (Stage 3 & 4).

WORK_DIR="${WORK_DIR:-$(pwd)/work}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"

if [ "$BUILD_STAGE" = "baseline" ]; then
  echo "=== [apply_ksu] BUILD_STAGE=baseline: skipping KernelSU-Next integration ==="
  exit 0
fi

KERNEL_PLATFORM_DIR="$WORK_DIR/kernel_platform"
COMMON_DIR="$KERNEL_PLATFORM_DIR/common"
KSUN_DIR="$KERNEL_PLATFORM_DIR/KernelSU-Next"
DRIVER_DIR="$COMMON_DIR/drivers"

if [ ! -d "$KSUN_DIR/kernel" ]; then
  echo "ERROR: KernelSU-Next kernel directory not found at $KSUN_DIR/kernel" >&2
  exit 1
fi

echo "=== [apply_ksu] Linking KernelSU-Next into $DRIVER_DIR ==="

ln -sfn "../../KernelSU-Next/kernel" "$DRIVER_DIR/kernelsu"

if ! grep -q "kernelsu" "$DRIVER_DIR/Makefile"; then
  printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$DRIVER_DIR/Makefile"
fi

if ! grep -q 'source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig"; then
  sed -i '/endmenu/i\source "drivers/kernelsu/Kconfig"' "$DRIVER_DIR/Kconfig"
fi

# Compute KSUN version code identically to upstream KernelSU-Next convention
COMMITS_COUNT=$(git -C "$KSUN_DIR" rev-list --count HEAD 2>/dev/null || echo 3420)
if [ "$COMMITS_COUNT" -lt 2684 ]; then
  BASE_VERSION=10200
else
  BASE_VERSION=30000
fi
KSU_VERSION=$((COMMITS_COUNT + BASE_VERSION))
KSU_COMMIT_SHA=$(git -C "$KSUN_DIR" rev-parse HEAD)

if [ -f "$KSUN_DIR/kernel/Makefile" ]; then
  sed -i "s/DKSU_VERSION=11998/DKSU_VERSION=${KSU_VERSION}/" "$KSUN_DIR/kernel/Makefile"
fi

# Guard against stackprotector-per-task macro mismatch on older 5.10 trees if present
if [ -f "$KSUN_DIR/kernel/ksu.c" ]; then
  sed -i 's/#if defined(CONFIG_STACKPROTECTOR) && (defined(CONFIG_ARM64) && !defined(CONFIG_STACKPROTECTOR_PER_TASK))/#if 0/' "$KSUN_DIR/kernel/ksu.c"
fi

mkdir -p "$WORK_DIR/meta"
echo "$KSU_COMMIT_SHA" > "$WORK_DIR/meta/ksu_commit.txt"
echo "$KSU_VERSION" > "$WORK_DIR/meta/ksu_version.txt"

echo "=== [apply_ksu] KernelSU-Next integrated (version=$KSU_VERSION, commit=${KSU_COMMIT_SHA:0:12}) ==="
