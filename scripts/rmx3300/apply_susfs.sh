#!/usr/bin/env bash
set -euo pipefail

# Integrate SUSFS into kernel_platform/common and KernelSU-Next (Stage 4 only).
# Fails hard if any patch reject remains unresolved.

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"

if [ "$BUILD_STAGE" != "susfs" ]; then
  echo "=== [apply_susfs] BUILD_STAGE=$BUILD_STAGE: skipping SUSFS integration ==="
  exit 0
fi

KERNEL_PLATFORM_DIR="$WORK_DIR/kernel_platform"
COMMON_DIR="$KERNEL_PLATFORM_DIR/common"
KSUN_DIR="$KERNEL_PLATFORM_DIR/KernelSU-Next"
SUSFS_DIR="$WORK_DIR/susfs4ksu"
KP_DIR="$WORK_DIR/kernel_patches"
COMPAT_PY="$REPO_ROOT/scripts/kernel_fix_patches/apply_kernel_compat.py"
COMPAT_STATE="$WORK_DIR/meta/susfs-compat-state.json"

mkdir -p "$WORK_DIR/meta"

echo "=== [apply_susfs] Copying SUSFS core files ==="
cp "$SUSFS_DIR/kernel_patches/fs/"* "$COMMON_DIR/fs/"
cp "$SUSFS_DIR/kernel_patches/include/linux/"* "$COMMON_DIR/include/linux/"

SUSFS_VERSION=$(grep '#define SUSFS_VERSION' "$COMMON_DIR/include/linux/susfs.h" | awk -F'"' '{print $2}')
SUSFS_COMMIT_SHA=$(git -C "$SUSFS_DIR" rev-parse HEAD)
echo "$SUSFS_VERSION" > "$WORK_DIR/meta/susfs_version.txt"
echo "$SUSFS_COMMIT_SHA" > "$WORK_DIR/meta/susfs_commit.txt"
echo "Detected SUSFS_VERSION=$SUSFS_VERSION (commit ${SUSFS_COMMIT_SHA:0:12})"

echo "=== [apply_susfs] Patching KernelSU-Next for SUSFS ==="
pushd "$KSUN_DIR" >/dev/null
find . -name "*.rej" -o -name "*.orig" -delete
KSU_PATCH="$SUSFS_DIR/kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch"

if patch --dry-run --forward --batch -p1 < "$KSU_PATCH" >/tmp/ksu-susfs-dryrun.log 2>&1; then
  patch --forward --batch --no-backup-if-mismatch -p1 < "$KSU_PATCH"
else
  echo "10_enable_susfs_for_ksu.patch had conflicts; applying companion fix patches for $SUSFS_VERSION..."
  cat /tmp/ksu-susfs-dryrun.log >&2
  FIX_DIR="$KP_DIR/next/susfs_fix_patches/$SUSFS_VERSION"
  if [ ! -d "$FIX_DIR" ]; then
    echo "ERROR: No susfs_fix_patches directory found for $SUSFS_VERSION at $FIX_DIR" >&2
    exit 1
  fi
  patch --forward --batch --no-backup-if-mismatch -p1 < "$KSU_PATCH" || true
  while IFS= read -r rej_file; do
    [ -z "$rej_file" ] && continue
    base_name=$(basename "$rej_file" .rej)
    fix_patch="$FIX_DIR/fix_${base_name}.patch"
    if [ ! -f "$fix_patch" ]; then
      echo "ERROR: Missing fix patch $fix_patch for rejected file $rej_file" >&2
      cat "$rej_file" >&2
      exit 1
    fi
    echo "Applying $fix_patch ..."
    patch --forward --batch --no-backup-if-mismatch -p1 < "$fix_patch"
    rm -f "$rej_file"
  done < <(find ./kernel -maxdepth 3 -name "*.rej")

  if [ -f "$FIX_DIR/overwrite_hook_mode.patch" ]; then
    patch --forward --batch --no-backup-if-mismatch -p1 < "$FIX_DIR/overwrite_hook_mode.patch"
  fi
  if [ -f "$FIX_DIR/ksu_toolkit.patch" ]; then
    patch --forward --batch --no-backup-if-mismatch -p1 < "$FIX_DIR/ksu_toolkit.patch"
  fi
fi

if find . -name "*.rej" | grep -q .; then
  echo "ERROR: Unresolved .rej files remain in KernelSU-Next!" >&2
  find . -name "*.rej" -print -exec cat {} \; >&2
  exit 1
fi
popd >/dev/null

echo "=== [apply_susfs] Patching Linux 5.10.226 kernel tree ==="
pushd "$COMMON_DIR" >/dev/null
find . -name "*.rej" -o -name "*.orig" -delete

python3 "$COMPAT_PY" --stage 1 --root "$COMMON_DIR" --kmi "android12-5.10" --sublevel 226 --soc "waipio" --state "$COMPAT_STATE"

MAIN_PATCH="$SUSFS_DIR/kernel_patches/50_add_susfs_in_gki-android12-5.10.patch"
if [ ! -f "$MAIN_PATCH" ]; then
  echo "ERROR: Missing main SUSFS patch at $MAIN_PATCH" >&2
  exit 1
fi

if ! patch --dry-run --forward --batch -p1 < "$MAIN_PATCH" >/tmp/kernel-susfs-dryrun.log 2>&1; then
  echo "ERROR: 50_add_susfs_in_gki-android12-5.10.patch did not apply cleanly!" >&2
  cat /tmp/kernel-susfs-dryrun.log >&2
  exit 1
fi

patch --forward --batch --no-backup-if-mismatch -p1 < "$MAIN_PATCH"
python3 "$COMPAT_PY" --stage 2 --root "$COMMON_DIR" --kmi "android12-5.10" --sublevel 226 --soc "waipio" --state "$COMPAT_STATE"

if find . -name "*.rej" | grep -q .; then
  echo "ERROR: Unresolved .rej files remain in kernel tree!" >&2
  find . -name "*.rej" -print -exec cat {} \; >&2
  exit 1
fi
popd >/dev/null

echo "=== [apply_susfs] Completed cleanly with zero rejects ==="
