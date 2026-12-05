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
| KernelSU-Next | `KernelSU-Next/KernelSU-Next` | `4c706b5938665866ebe16944a481a7b91e3396af` (`v3.4.2`) | 阶段 3/4 Root 方案 |
| SUSFS | `simonpunk/susfs4ksu` | `gki-android12-5.10` (`v2.4.0`, 构建时记录精确 Commit SHA) | 阶段 4 Root 隐藏补丁 |

## 2. 本仓库新增的 RMX3300 专用文件

- [manifests/a15/rmx3300_a15_5.10.226.xml](file:///e:/OnePlus_KernelSU_SUSFS/manifests/a15/rmx3300_a15_5.10.226.xml)：RMX3300 固定 Commit 清单（不拉取 OnePlus 10 Pro DTB/DTBO）
- [config/rmx3300_baseline.fragment](file:///e:/OnePlus_KernelSU_SUSFS/config/rmx3300_baseline.fragment)：仅设置 `CONFIG_LOCALVERSION="-android12-9-o"` 与禁用 `LOCALVERSION_AUTO`，保留原厂 `gki_defconfig`
- [anykernel3/rmx3300_anykernel.sh](file:///e:/OnePlus_KernelSU_SUSFS/anykernel3/rmx3300_anykernel.sh)：启用 `do.devicecheck=1`（匹配 `RE547F`/`RMX3300`/`RMX3300CN`）、`do.check_boot_version=1`、`patch_vbmeta_flag=0`
- `scripts/rmx3300/*.sh`：分阶段源码拉取、KSUN 集成、SUSFS 集成（零 `.rej` 门禁）、配置、编译、验证与打包脚本
- [.github/workflows/rmx3300-build.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-build.yml)：RMX3300 专用自动编译工作流

## 3. 待后续 CI 实测填充项

- 阶段 2（`baseline`）首次 CI 编译日志与 `Image` SHA256
- 阶段 3（`kernelsu`）`v3.4.2` 编译结果与真机验证
- 阶段 4（`susfs`）`10_enable_susfs_for_ksu.patch` 对 `v3.4.2` 的实际冲突检查与最小修复记录（若 `v3.4.2` 与最新 `gki-android12-5.10` 存在函数差异，将把最小补丁保留在 `patches/kernelsu/` 并记录在此文档）
