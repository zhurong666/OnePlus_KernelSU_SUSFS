# RMX3300 源码与补丁变更记录（PATCH_LOG）

## 1. 源码基线与固定 Commit

| 组件 | 仓库 | 固定 Ref / Commit | 用途 |
| --- | --- | --- | --- |
| 内核源码 | `OnePlusOSS/android_kernel_common_oneplus_sm8450` | `e0e7c434bc44681d775bec0dfefa8297e76c0d12` (`5.10.226`, `KMI_GENERATION=9`) | 与 `RMX3300_15.0.0.1410` 同 KMI/同子版本 P0 内核基线 |
| Oplus 存储模块源码 | `OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8450` | `877203a7cf9b79973d44a9db716490f95d820110` | 为 `drivers/soc/oplus/storage` 符号链接提供 `vendor/oplus/kernel/storage`（不打包其 DTB/DTBO） |
| 对照官方树 | `realme-kernel-opensource/realme_gt2pro-AndroidV-kernel-source` | `0700845ca7f6e0f27a3fc6dbb1de30a3a4002d7b` (`5.10.209`) | 核对 `gki_defconfig`（0 差异）与 `abi_gki_aarch64_oplus`（仅 1 符号差异 `mdmreason_set`） |
| Clang 工具链 | `kernelplatform/prebuilts-master/clang/host/linux-x86` | `0fc3d01a780023469b7acc18c56a9cf5099a6d6c` (`clang-r416183b`) | 匹配官方 `build.config.common` 指定工具链 |
| Build Tools | `kernel/prebuilts/build-tools` | `10ab783184f77d3ea15bf666426a7138b0f62bfc` | `pahole` 等内核构建工具 |
| AnyKernel3 | `WildKernels/AnyKernel3` | `0b46673ae91aee8d60bd6ee257b4d56d3f6a0114` | 解包 `boot` 并保留原厂 ramdisk，仅替换 `Image` |
| KernelSU-Next | `KernelSU-Next/KernelSU-Next` | `47e287fefcb913606e383d0209a2344f3bb7b333` (`33496`, `v3.4.2` 阶段 3 单独可用 `4c706b59...`) | 阶段 4 与 SUSFS v2.4.0 精确匹配提交（`2026-11-09`） |
| SUSFS | `simonpunk/susfs4ksu` | `5436438b5cc77f146e04f71070da153dabe17a9d` (`gki-android12-5.10`, `v2.4.0`) | 阶段 4 Root 隐藏补丁（与 `47e287fe` 同日同步提交） |
| 适配补丁集 | `WildKernels/kernel_patches` | `b6690c6c66a05f873faf460daaaac1c84de9d720` | 提供 `next/susfs_fix_patches/v2.4.0/`（含 `fix_setuid_hook.c.patch` 等） |

## 2. 本仓库新增的 RMX3300 专用文件

- [manifests/a15/rmx3300_a15_5.10.226.xml](file:///e:/OnePlus_KernelSU_SUSFS/manifests/a15/rmx3300_a15_5.10.226.xml)：RMX3300 固定 Commit 清单（不拉取 OnePlus 10 Pro DTB/DTBO）
- [config/rmx3300_baseline.fragment](file:///e:/OnePlus_KernelSU_SUSFS/config/rmx3300_baseline.fragment)：仅设置 `CONFIG_LOCALVERSION="-android12-9-o"` 与禁用 `LOCALVERSION_AUTO`，保留原厂 `gki_defconfig`
- [anykernel3/rmx3300_anykernel.sh](file:///e:/OnePlus_KernelSU_SUSFS/anykernel3/rmx3300_anykernel.sh)：启用 `do.devicecheck=1`（匹配 `RE547F`/`RMX3300`/`RMX3300CN`）、`do.check_boot_version=1`、`patch_vbmeta_flag=0`
- `scripts/rmx3300/*.sh`：分阶段源码拉取、KSUN 集成、SUSFS 集成（零 `.rej` 门禁）、配置、编译、验证与打包脚本
- [.github/workflows/rmx3300-build.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-build.yml)：RMX3300 专用自动编译工作流

## 3. 阶段四补丁冲突分析与解决记录

1. **阶段四首轮失败原因分析**：
   - `KernelSU-Next v3.4.2`（`4c706b59...`，2026-10-13）早于 `SUSFS v2.4.0`（2026-11-08 升版），缺少后续上游引入的 `kernel/preinit/preinit.c`、`preinit.h` 等结构，且 `setuid_hook.c`、`sucompat.c`、`ksud_integration.c`、`dispatch.c`、`supercall.c` 上下文不同，导致 `10_enable_susfs_for_ksu.patch` 及 `WildKernels/kernel_patches` `v2.4.0` fix 补丁产生 `.rej` 冲突。
2. **最小修复与版本锁定方案**：
   - 经代码级核对，将 `KernelSU-Next`、`simonpunk/susfs4ksu`（`gki-android12-5.10`）与 `WildKernels/kernel_patches`（`v2.4.0`）三者共同锁定在同日配套提交：`47e287fefcb913606e383d0209a2344f3bb7b333` + `5436438b5cc77f146e04f71070da153dabe17a9d` + `b6690c6c66a05f873faf460daaaac1c84de9d720`（处于 `2026-11-22` 大改 SUSFS LKM 之前，32 个补丁目标文件全部存在且上下文一致）。
   - 同时在 `configure.sh` 显式启用 `v2.4.0` 新增的 `CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER=y`。

## 4. 真机 `boot_a` 解包与首次刷入重启根因修复

1. **实机镜像核查（`stock_backup/current_boot_a.img`）**：
   - `header_version = 4`，`kernel` 为未压缩 ARM64 `Image`（48,045,164 bytes），内含 `oplus_storage` / `oplus_file_monitor` / `oplus_bsp_storage_io_metrics`（无 `mdmreason_set`）。
   - `ramdisk`（`lz4_legacy`，2,194,248 bytes）内包含 `KernelSU-Next` LKM 修补残留：`init`（`ksuinit`）、`init.real`（原厂 `/init`）、`kernelsu.ko`、`ksu_config`（`bundled=1`）。
2. **故障根因**：
   - 直接在 LKM 修补后的 `boot_a` 上刷入内置 `CONFIG_KSU=y` 的 AnyKernel3 包时，原脚本保留了带 `ksuinit` 与 `kernelsu.ko` 的 ramdisk，导致 PID 1 `/init` 尝试在已内置 KSU 的内核中重复加载 `kernelsu.ko`，引发开机冲突重启。
3. **修复**：
   - 更新 [rmx3300_anykernel.sh](file:///e:/OnePlus_KernelSU_SUSFS/anykernel3/rmx3300_anykernel.sh)：在 `unpack_ramdisk` 后自动检测 `$RAMDISK/init.real` 与 `$RAMDISK/kernelsu.ko`，自动删除 `kernelsu.ko`、`ksu_config` 并将 `init.real` 恢复为原厂 `init`（权限 `0750`）。
