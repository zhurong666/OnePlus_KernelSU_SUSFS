#!/usr/bin/env bash
set -euo pipefail

# Compile ARM64 GKI Image and Image.gz for RMX3300.

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
BUILD_TIMESTAMP="${BUILD_TIMESTAMP:-}"

KERNEL_PLATFORM_DIR="$WORK_DIR/kernel_platform"
COMMON_DIR="$KERNEL_PLATFORM_DIR/common"
OUT_DIR="$COMMON_DIR/out"
META_DIR="$WORK_DIR/meta"

CLANG_BIN=$(cat "$META_DIR/clang_bin.txt")
export PATH="$CLANG_BIN:$KERNEL_PLATFORM_DIR/prebuilts/kernel-build-tools/linux-x86/bin:$PATH"
export ARCH=arm64
export SUBARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export LLVM=1
export LLVM_IAS=1
export PAHOLE="$KERNEL_PLATFORM_DIR/prebuilts/kernel-build-tools/linux-x86/bin/pahole"
export LD=ld.lld HOSTLD=ld.lld AR=llvm-ar NM=llvm-nm
export OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip

mkdir -p "$META_DIR"

# Record toolchain & host environment for build-info.txt (shell-escaped via %q)
{
  printf 'CLANG_VERSION=%q\n' "$("$CLANG_BIN/clang" --version | head -n1)"
  printf 'LLD_VERSION=%q\n' "$("$CLANG_BIN/ld.lld" --version | head -n1)"
  printf 'MAKE_VERSION=%q\n' "$(make --version | head -n1)"
  printf 'PYTHON_VERSION=%q\n' "$(python3 --version)"
  printf 'HOST_OS=%q\n' "$(grep PRETTY_NAME /etc/os-release | cut -d'"' -f2 || uname -a)"
} > "$META_DIR/toolchain.env"

pushd "$COMMON_DIR" >/dev/null

if [ -n "$BUILD_TIMESTAMP" ]; then
  export KBUILD_BUILD_TIMESTAMP="$BUILD_TIMESTAMP"
else
  export KBUILD_BUILD_TIMESTAMP="$(date -u)"
fi
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-realme}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-rmx3300-ci}"
export KBUILD_BUILD_VERSION=1
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(date -u +%s)}"

echo "$KBUILD_BUILD_TIMESTAMP" > "$META_DIR/build_timestamp.txt"

KCFLAGS="-fdebug-prefix-map=${WORK_DIR}=. -fmacro-prefix-map=${WORK_DIR}=. -ffile-prefix-map=${WORK_DIR}=. -no-canonical-prefixes -Qunused-arguments -Wno-unused-command-line-argument -Wno-error -D__ANDROID_COMMON_KERNEL__"
KCPPFLAGS="-fdebug-prefix-map=${WORK_DIR}=. -fmacro-prefix-map=${WORK_DIR}=. -ffile-prefix-map=${WORK_DIR}=."

echo "=== [build] Building Image & Image.gz with $(nproc) threads ==="
START_TS=$(date +%s)
set -o pipefail
make -j"$(nproc)" O="$OUT_DIR" \
  KCFLAGS="$KCFLAGS" \
  KCPPFLAGS="$KCPPFLAGS" \
  Image Image.gz 2>&1 | tee "$OUT_DIR/build.log"
END_TS=$(date +%s)

echo "$((END_TS - START_TS))" > "$META_DIR/build_seconds.txt"
popd >/dev/null

echo "=== [build] Finished in $((END_TS - START_TS))s ==="
