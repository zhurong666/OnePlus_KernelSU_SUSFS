#!/usr/bin/env bash
set -euo pipefail

# Fetch pinned RMX3300 kernel sources, toolchains, AnyKernel3, and optional KSUN/SUSFS.
# Environment inputs:
#   REPO_ROOT       - root of this repository (defaults to PWD)
#   WORK_DIR        - working directory for kernel build (defaults to $REPO_ROOT/work)
#   MANIFEST_PATH   - path to manifest XML
#   BUILD_STAGE     - baseline | kernelsu | susfs
#   KSU_REF         - pinned KernelSU-Next tag/commit (used when BUILD_STAGE != baseline)
#   SUSFS_REF       - pinned susfs4ksu branch/commit (used when BUILD_STAGE == susfs)
#   TARGET_REPO     - GitHub repository (owner/name) for optional toolchain-cache lookup

REPO_ROOT="${REPO_ROOT:-$(pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/work}"
MANIFEST_PATH="${MANIFEST_PATH:-$REPO_ROOT/manifests/a15/rmx3300_a15_5.10.226.xml}"
BUILD_STAGE="${BUILD_STAGE:-baseline}"
KSU_REF="${KSU_REF:-47e287fefcb913606e383d0209a2344f3bb7b333}"
SUSFS_REF="${SUSFS_REF:-5436438b5cc77f146e04f71070da153dabe17a9d}"
KP_REF="${KP_REF:-b6690c6c66a05f873faf460daaaac1c84de9d720}"
TARGET_REPO="${TARGET_REPO:-}"

mkdir -p "$WORK_DIR"

echo "=== [fetch_sources] Stage=$BUILD_STAGE | Manifest=$MANIFEST_PATH ==="

python3 - "$MANIFEST_PATH" "$WORK_DIR" "$TARGET_REPO" <<'PY'
import glob
import os
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

manifest_path, work_dir, target_repo = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(work_dir, exist_ok=True)
os.chdir(work_dir)

nproc = str(os.cpu_count() or 4)
toolchain_map = {
    "clang/host/linux-x86": "clang",
    "prebuilts/build-tools": "build-tools",
    "AnyKernel3": "AnyKernel3",
}

root = ET.parse(manifest_path).getroot()
remotes = {r.get("name"): r.get("fetch").rstrip("/") for r in root.findall("remote")}
default = root.find("default")
def_remote = default.get("remote") if default is not None else None
def_rev = default.get("revision") if default is not None else None

tasks = []
for proj in root.findall("project"):
    name = proj.get("name")
    path = proj.get("path", name)
    remote = proj.get("remote", def_remote)
    rev = proj.get("revision", def_rev)
    base = remotes.get(remote, "")
    if "github.com" in base:
        url = f"{base}/{name}/archive/{rev}.tar.gz"
        strip = "--strip-components=1"
    elif "git.codelinaro.org" in base:
        url = f"{base}/{name}/-/archive/{rev}.tar.gz"
        strip = "--strip-components=1"
    elif "googlesource.com" in base:
        url = f"{base}/{name}/+archive/{rev}.tar.gz"
        strip = ""
    else:
        raise RuntimeError(f"Unsupported remote URL: {base}")
    tasks.append((name, path, url, strip, rev))

def sync_one(task):
    name, path, url, strip, rev = task
    os.makedirs(path, exist_ok=True)
    shm_dir = f"/dev/shm/rmx_sync_{abs(hash(name)) % 1000000}"
    label = next((lbl for k, lbl in toolchain_map.items() if k in name), None)

    for attempt in range(1, 4):
        shutil.rmtree(shm_dir, ignore_errors=True)
        os.makedirs(shm_dir, exist_ok=True)
        try:
            used_cache = False
            if label and target_repo:
                base_url = f"https://github.com/{target_repo}/releases/download/toolchain-cache"
                base_file = f"{label}-{rev}.tar.gz"
                code = subprocess.check_output(
                    ["curl", "-IsL", "--connect-timeout", "15", "-o", "/dev/null", "-w", "%{http_code}", f"{base_url}/{base_file}"],
                    text=True,
                ).strip()
                if code == "200":
                    print(f"[CACHE] Fetching {base_file} from toolchain-cache")
                    subprocess.run(
                        f"aria2c -x16 -s16 -k1M -j16 --retry-wait=3 --max-tries=5 -d {shm_dir} --file-allocation=none --quiet -o {base_file} '{base_url}/{base_file}'",
                        shell=True, check=True,
                    )
                    used_cache = True
                else:
                    parts = []
                    for c in "abcdefghijklmnopqrstuvwxyz":
                        p_name = f"{base_file}.parta{c}"
                        p_code = subprocess.check_output(
                            ["curl", "-IsL", "--connect-timeout", "15", "-o", "/dev/null", "-w", "%{http_code}", f"{base_url}/{p_name}"],
                            text=True,
                        ).strip()
                        if p_code == "200":
                            parts.append((p_name, f"{base_url}/{p_name}"))
                        else:
                            break
                    if parts:
                        print(f"[CACHE] Fetching {len(parts)} parts for {base_file}")
                        urls_file = os.path.join(shm_dir, "parts.urls")
                        with open(urls_file, "w") as f:
                            for pn, pu in parts:
                                f.write(f"{pu}\n  out={pn}\n")
                        subprocess.run(
                            f"aria2c -x16 -s16 -k1M -j16 --retry-wait=3 --max-tries=5 -d {shm_dir} --file-allocation=none --quiet --input-file={urls_file}",
                            shell=True, check=True,
                        )
                        used_cache = True

            if used_cache:
                part_files = sorted(glob.glob(os.path.join(shm_dir, "*.part*")))
                src_cmd = f"cat {' '.join(part_files)}" if part_files else f"cat {os.path.join(shm_dir, base_file)}"
                subprocess.run(
                    f"{src_cmd} | tar -I 'pigz -p {nproc} -b 256' -x --record-size=1M --no-same-owner -C '{path}' {strip}",
                    shell=True, check=True,
                )
            else:
                archive = os.path.join(shm_dir, "archive.tar.gz")
                print(f"[DIRECT] Downloading {name} ({rev[:12]})")
                subprocess.run(
                    f"aria2c -x16 -s16 -k1M -j16 --allow-overwrite=true --retry-wait=5 --max-tries=8 -d '{shm_dir}' -o archive.tar.gz --quiet '{url}'",
                    shell=True, check=True,
                )
                subprocess.run(
                    f"tar -I 'pigz -p {nproc} -b 256' -x --record-size=1M --no-same-owner -f '{archive}' -C '{path}' {strip}",
                    shell=True, check=True,
                )
            print(f"[OK] Synced {name} -> {path}")
            return True
        except Exception as exc:
            print(f"[RETRY {attempt}/3] Failed syncing {name}: {exc}", file=sys.stderr)
            time.sleep(4)
        finally:
            shutil.rmtree(shm_dir, ignore_errors=True)
    return False

with ThreadPoolExecutor(max_workers=min(4, len(tasks))) as pool:
    results = list(pool.map(sync_one, tasks))

if not all(results):
    raise SystemExit("ERROR: One or more manifest projects failed to download.")
PY

COMMON_DIR="$WORK_DIR/kernel_platform/common"
if [ ! -f "$COMMON_DIR/Makefile" ]; then
  echo "ERROR: Kernel Makefile missing at $COMMON_DIR/Makefile" >&2
  exit 1
fi

VERSION=$(grep '^VERSION *=' "$COMMON_DIR/Makefile" | awk '{print $3}')
PATCHLEVEL=$(grep '^PATCHLEVEL *=' "$COMMON_DIR/Makefile" | awk '{print $3}')
SUBLEVEL=$(grep '^SUBLEVEL *=' "$COMMON_DIR/Makefile" | awk '{print $3}')
KERNEL_FULL_VER="${VERSION}.${PATCHLEVEL}.${SUBLEVEL}"
echo "Detected Kernel Version: $KERNEL_FULL_VER"

if [ "$KERNEL_FULL_VER" != "5.10.226" ]; then
  echo "ERROR: Expected kernel version 5.10.226, got $KERNEL_FULL_VER" >&2
  exit 1
fi

if [ ! -f "$COMMON_DIR/drivers/soc/oplus/storage/Kconfig" ]; then
  echo "ERROR: Symlink target drivers/soc/oplus/storage/Kconfig missing (expected vendor/oplus/kernel/storage)" >&2
  exit 1
fi

if [ "$BUILD_STAGE" = "kernelsu" ] || [ "$BUILD_STAGE" = "susfs" ]; then
  KSUN_DIR="$WORK_DIR/kernel_platform/KernelSU-Next"
  rm -rf "$KSUN_DIR"
  echo "Cloning KernelSU-Next at ref=$KSU_REF ..."
  git clone https://github.com/KernelSU-Next/KernelSU-Next.git "$KSUN_DIR"
  git -C "$KSUN_DIR" checkout "$KSU_REF"
  git -C "$KSUN_DIR" submodule update --init --recursive
  echo "Resolved KSUN commit: $(git -C "$KSUN_DIR" rev-parse HEAD)"
fi

if [ "$BUILD_STAGE" = "susfs" ]; then
  SUSFS_DIR="$WORK_DIR/susfs4ksu"
  KP_DIR="$WORK_DIR/kernel_patches"
  rm -rf "$SUSFS_DIR" "$KP_DIR"
  echo "Cloning susfs4ksu ($SUSFS_REF) ..."
  git clone --depth=1 --branch "$SUSFS_REF" https://gitlab.com/simonpunk/susfs4ksu.git "$SUSFS_DIR" || {
    git clone https://gitlab.com/simonpunk/susfs4ksu.git "$SUSFS_DIR"
    git -C "$SUSFS_DIR" checkout "$SUSFS_REF"
  }
  echo "Resolved SUSFS commit: $(git -C "$SUSFS_DIR" rev-parse HEAD)"
  echo "Cloning WildKernels/kernel_patches ($KP_REF) ..."
  git clone https://github.com/WildKernels/kernel_patches.git "$KP_DIR"
  git -C "$KP_DIR" checkout "$KP_REF"
  echo "Resolved kernel_patches commit: $(git -C "$KP_DIR" rev-parse HEAD)"
fi

echo "=== [fetch_sources] Completed successfully ==="
