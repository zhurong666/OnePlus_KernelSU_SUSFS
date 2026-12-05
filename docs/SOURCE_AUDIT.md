# RMX3300（Realme GT 2 Pro）第一阶段源码调查报告（SOURCE_AUDIT）

> **调查日期**：2026-12-05  
> **目标设备**：Realme GT 2 Pro 国行（`RMX3300` / 项目代号 `ferrari` / 内部板级编号 `21631`）  
> **目标系统**：realme UI 6.0 / `RMX3300_15.0.0.1410(CN01)` / Android 15  
> **目标内核**：`5.10.226-android12-9-o`（`android12-5.10`，ARM64）  
> **阶段约束**：本阶段仅完成源码与仓库调查，不修改任何编译工作流、内核脚本或配置代码。

---

## 一、调查结论摘要

1. **官方 Android 15（Android V）源码存在，但版本停留在 `5.10.209`**：  
   Realme 官方开源组织 `realme-kernel-opensource` 发布了 `realme_gt2pro-AndroidV-kernel-source` 与 `realme_gt2pro-AndroidV-vendor-source`（对应 `RMX3300_15.0.0.110(CN01)`，2025-07-07 提交），其内核版本为 **`5.10.209`**（`KMI_GENERATION=9`，`android12-5.10`），**尚未发布 `15.0.0.1410(CN01)` 对应的 `5.10.226` 源码**。
2. **与 `OnePlusOSS` `5.10.226` 源码高度同源但存在目录/符号差异**：  
   `OnePlusOSS/android_kernel_common_oneplus_sm8450` 的 `oneplus/sm8450_v_15.0.0_oneplus_10_pro` 分支（最新提交 `e0e7c434...`）为 **`5.10.226`**，与官方 `realme_gt2pro-AndroidV-kernel-source` 相比，`gki_defconfig` 完全一致（0 行差异）、`build.config.common` 完全一致、`abi_gki_aarch64_oplus` 仅差 1 个符号（Realme 列表多出 `mdmreason_set`）；差异在于 Realme 源码的 `drivers/soc/oplus/` 包含更多 Oplus 模块源码，而 `OnePlusOSS` 的 `modules_and_devicetree` 不包含 `ferrari/21631` 设备树。
3. **社区 `Realme-GT-2-PRO` 仓库不适用于 realme UI 6.0**：  
   `Realme-GT-2-PRO` 组织下的仓库（`lineage-21`）为 `5.10.198`（Android 14 / LineageOS 21，2024-08 最后更新），不能用于 Android 15 原厂系统的 `5.10.226-android12-9-o`。
4. **此前 `WildKernels/GKI_KernelSU_SUSFS` 黑屏无限重启的直接原因**：  
   `GKI_KernelSU_SUSFS` 提供的是纯 AOSP 通用 GKI 镜像，缺失 Oplus 内核对 `abi_gki_aarch64_oplus` 符号与 Oplus KABI 扩展的支持，导致原厂 `vendor_boot` / `vendor_dlkm` 中的 Oplus 厂商模块加载失败或结构体偏移错位，进而崩溃重启。
5. **当前仓库（`OnePlus_KernelSU_SUSFS` Fork）现状**：  
   本仓库当前仍保留 WildKernels 面向全系 OnePlus 设备的 CI 架构（要求 `model` 必须以 `OP` 开头、默认开启 `OP_OPT` / `OP_BBR3` / `OP_BBG` / `OP_DS` / `OP_NTSYNC` / `blacklist_modules` / `fake_config.patch` 等非 P0 功能、将 `LOCALVERSION` 改为 `-android12-OP-WILD`），尚无针对 `RMX3300` 的独立配置、P0 最小基线工作流与真机验证数据。

---

## 二、内核与设备树源码仓库调查

### 2.1 官方源码（`realme-kernel-opensource`）

| 仓库 | 分支 | Commit SHA | 更新日期 | 内核版本 | 说明 |
| --- | --- | --- | --- | --- | --- |
| `realme-kernel-opensource/realme_gt2pro-AndroidV-kernel-source` | `master` | `0700845ca7f6e0f27a3fc6dbb1de30a3a4002d7b` | 2025-07-07 (push 2025-07-21) | `5.10.209` | Commit: `Synchronize code for realme RMX3300_15.0.0.110(CN01)` |
| `realme-kernel-opensource/realme_gt2pro-AndroidV-vendor-source` | `master` | `fd3763335578ea33da0450c8f2580b25ea3d251e` | 2025-07-07 (push 2025-07-21) | N/A (DT/Vendor) | 包含 `ferrari-21631` DTS 与 `oplus/config/` |
| `realme-kernel-opensource/realme_gt2pro-AndroidU-kernel-source` | `master` | `bde249edb170feafb6c6cd2a870fca689e7d8fc4` | 2024-03-06 | `5.10.168` | Android 14（历史版本） |
| `realme-kernel-opensource/realme_gt2pro-AndroidT-kernel-source` | `master` | `122624c96e4e254368a5d689648f7ea9d20f4b97` | 2023-07-05 | `5.10.136` | Android 13（历史版本） |
| `realme-kernel-opensource/realme_GT2pro-AndroidS-kernel-source` | `master` | `5487e10c01b63176736df0de077160f52c9b1286` | 2022-06-27 | `5.10.66` | Android 12（历史版本） |

`realme_gt2pro-AndroidV-kernel-source` 关键构建参数：
- `build.config.common`：
  - `BRANCH=android12-5.10`
  - `KMI_GENERATION=9`
  - `CLANG_PREBUILT_BIN=prebuilts-master/clang/host/linux-x86/clang-r416183b/bin`
  - `LLVM=1`, `DEPMOD=depmod`, `DTC=dtc`, `IN_KERNEL_MODULES=1`, `DO_NOT_STRIP_MODULES=1`
- `build.config.msm.waipio`：
  - `MSM_ARCH=waipio`
  - `BOOT_IMAGE_HEADER_VERSION=3`（实际设备端为 v3/v4，需实机确认）
  - `BASE_ADDRESS=0x80000000`, `PAGE_SIZE=4096`
  - `BUILD_VENDOR_DLKM=1`, `TRIM_UNUSED_MODULES=1`, `DT_OVERLAY_SUPPORT=1`
  - 若存在 `oplus/config/build.config.msm.wapio.oplus`，会应用 `waipio_oplus.config` 并加载 `abi_gki_aarch64_oplus_internal`。
- `arch/arm64/configs/`：包含 `gki_defconfig` 及 `vendor/waipio_GKI.config`、`vendor/waipio_consolidate.config` 等。
- `realme_gt2pro-AndroidV-vendor-source` 确认包含 RMX3300 专属设备树与配置：
  - `kernel_platform/qcom/proprietary/devicetree/oplus/ferrari-21631-waipio-overlay.dts`
  - `kernel_platform/qcom/proprietary/devicetree/oplus/ferrari_21631_overlay_common.dtsi`
  - `kernel_platform/qcom/proprietary/devicetree/oplus/nfc/ferrari-nfc-sn100t.dtsi`
  - `kernel_platform/qcom/proprietary/devicetree/oplus/oplus_chg/oplus-chg-21631.dtsi`
  - `kernel_platform/qcom/proprietary/devicetree/oplus/sensor/ferrari-oplus-sensor.dtsi`
  - `kernel_platform/qcom/proprietary/devicetree/oplus/tp/mtp21631-s3908-firmware.dtsi`
  - `kernel_platform/oplus/config/waipio_oplus.config` / `abi_gki_aarch64_oplus_internal` / `modules.list.oplus`

### 2.2 `OnePlusOSS`（OnePlus 10 Pro / SM8450）对比

| 仓库 | 分支 / Commit | 日期 | 内核版本 | 备注 |
| --- | --- | --- | --- | --- |
| `OnePlusOSS/android_kernel_common_oneplus_sm8450` | `oneplus/sm8450_v_15.0.0_oneplus_10_pro` (`e0e7c434bc44681d775bec0dfefa8297e76c0d12`) | 2025-11-28 | `5.10.226` | `NE2211_15.0.0.1302(EX01)`，`BRANCH=android12-5.10`, `KMI_GENERATION=9` |
| `OnePlusOSS/android_kernel_common_oneplus_sm8450` | `210ba17c8f19beed0212eb4f209109e35ef35746` | 2025-04-15 | `5.10.209` | `15.0.0.700`（`OP10pro-5.10.209.json` 使用） |
| `OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8450` | `oneplus/sm8450_v_15.0.0_oneplus_10_pro` (`877203a7cf9b79973d44a9db716490f95d820110`) | 2025-11-28 | N/A | 仅含 `wly/20846/2084A/20865` DTS，不含 `ferrari/21631` |

**Realme AndroidV (`5.10.209`) vs OnePlusOSS (`5.10.226`) 核心差异核查：**
1. `arch/arm64/configs/gki_defconfig`：**完全一致（0 行差异）**。
2. `build.config.common`：**完全一致**（`android12-5.10`，`KMI_GENERATION=9`，`clang-r416183b`）。
3. `android/abi_gki_aarch64_oplus`：仅 1 个符号差异（Realme 列表含 `mdmreason_set`）。
4. `drivers/soc/oplus/` 与 `drivers/soc/Makefile`：
   - `OnePlusOSS` 的 common 仓库仅保留 `oplus/storage/`；
   - `realme_gt2pro-AndroidV-kernel-source` 额外包含 `boot, device_info, dfr, dft, hans, mdmfeature, mdmrst, multimedia, oplus_consumer_ir, power, sensor, storage`，受 `OPLUS_FEATURE_*` 与 `CONFIG_OPLUS_*` 控制（注意：纯 GKI 构建时未开启 `waipio_oplus.config` 中的特定模块选项，且默认 `drivers/soc/oplus/Kconfig` 与 `Makefile` 不在 `drivers/soc/oplus/` 根目录，而是由 `drivers/soc/Makefile` 按 `OPLUS_FEATURE_*` 条件编译或作为外部模块编译）。

### 2.3 社区仓库调查

| 仓库 | 分支 | Commit SHA | 内核版本 | 适用性评估 |
| --- | --- | --- | --- | --- |
| `Realme-GT-2-PRO/android_kernel_oneplus_sm8450` | `lineage-21` | `e59616a8746fdf0f22d9619b0acceb79a1593dbe` | `5.10.198` | 不适用：2024-08 归档，面向 LineageOS 21 (A14) |
| `Realme-GT-2-PRO/android_kernel_oneplus_sm8450-devicetrees` | `lineage-21` | `97cf97e23083469e1cf3063fb0c112a26cbfa47c` | N/A | 仅作 LineageOS 分区/DT 参考 |
| `Realme-GT-2-PRO/android_kernel_oneplus_sm8450-modules` | `lineage-21` | `e6de995d686de0f5631509ebb85c30d221628031` | N/A | 仅作 LineageOS 模块参考 |
| `pjgowtham/android_kernel_oneplus_sm8450` | `stock_changes_CPH2487_15.0.0.830` | `ef36125b2cbadfabbfc5b7b373c5118ec2c23e24` | `5.10.226` | OnePlus 10 Pro/10T 社区参考树 |
| `pjgowtham/android_kernel_oneplus_sm8450` | `lineage-22.1` / `23.2` / `24.0` | `dec260d9...` / `91493558...` / `af833e86...` | `5.10.228` / `5.10.246` / `6.6.144` | 仅作社区参考 |
| `Machad3x/android_kernel_oneplus_sm8450` | `lineage-23.0-ksu` | `f50c10d9d020252e4d6a3541790b966533cafd63` | - | 社区衍生树，不作为原厂基线 |

---

## 三、KernelSU-Next 与 SUSFS 源码及补丁调查

### 3.1 KernelSU-Next
- 官方仓库：`https://github.com/KernelSU-Next/KernelSU-Next`
- Tag `v3.4.2`（2026-10-13）：Commit SHA **`4c706b5938665866ebe16944a481a7b91e3396af`**
- `dev` 分支当前 Commit SHA：`56518993767cdbfe6da30a9bec95419c1868dfc7`
- 架构与集成方式（基于 `v3.4.2/kernel/Kbuild` 与 `Kconfig` 实测确认）：
  - `CONFIG_KSU` 依赖 `KPROBES && EXT4_FS`；
  - 默认使用 `syscall_hook_manager.o` + `arm64/syscall_hook.o` + `lsm_hook.o`（非旧版 manual hook）；
  - `kernel/runtime/boot_event.c` 存在，与 `WildKernels/kernel_patches` 的 `v2.4.0` fix patch 结构对应。
- **待确认项**：设备当前显示的 `3.4.2-spoofed` 是否指在官方 `v3.4.2` 基础上集成 SUSFS 伪装，或另有第三方分支/补丁。

### 3.2 SUSFS（`simonpunk/susfs4ksu`）
- 官方 GitLab：`https://gitlab.com/simonpunk/susfs4ksu`
- 目标分支：`gki-android12-5.10`
- 当前版本：`kernel_patches/include/linux/susfs.h` 定义 `#define SUSFS_VERSION "v2.4.0"`
- 最新审计 Commit：`d85ed77b9a7de1f345fef1b28c593d801715d714`（2026-12-04，`kernel: selinux_hide: optimize susfs_av_rule_hash()...`）；`v2.4.0` 版本升版起始 Commit 为 `45a057536ddba12fd59fb583a8f5375f83be703e`（2026-11-08）。
- `50_add_susfs_in_gki-android12-5.10.patch` 修改的内核文件清单（27 个文件）：
  - `block/ioprio.c`, `drivers/input/input.c`, `fs/Makefile`, `fs/exec.c`, `fs/namei.c`, `fs/namespace.c`, `fs/notify/fdinfo.c`, `fs/open.c`, `fs/proc/base.c`, `fs/proc/bootconfig.c`, `fs/proc/fd.c`, `fs/proc/task_mmu.c`, `fs/proc_namespace.c`, `fs/read_write.c`, `fs/readdir.c`, `fs/stat.c`, `fs/statfs.c`, `fs/super.c`, `kernel/kallsyms.c`, `kernel/reboot.c`, `kernel/sys.c`, `mm/memory.c`, `security/selinux/avc.c`, `security/selinux/hooks.c`, `security/selinux/selinuxfs.c`, `security/selinux/ss/services.c`, `security/selinux/status.c`。
- 本仓库已自带 `scripts/kernel_fix_patches/apply_kernel_compat.py`，针对 `android12-5.10` 存在关键兼容规则：
  - `namei-set-nameidata-3arg`（stage 2：`set_nameidata` 3 参数适配）
  - `old-kernel-show-pad-return`（stage 2：`task_mmu.c` 无 `show_pad:` 标签时替换为 `return 0;`）
  - `vma-pad-start-fallback`（stage 2：`VMA_PAD_START` 回退宏）
- `WildKernels/kernel_patches/next/susfs_fix_patches/v2.4.0/` 已包含 `fix_Kbuild.patch`、`fix_dispatch.c.patch`、`fix_init.c.patch`、`fix_kernel_umount.c.patch`、`fix_rules.c.patch`、`fix_setuid_hook.c.patch`、`fix_sucompat.c.patch`、`fix_supercall.c.patch`、`ksu_toolkit.patch`、`overwrite_hook_mode.patch`（无 `fix_50_add_susfs_in_gki-android12-5.10.patch`，表明 5.10 主补丁配合 `apply_kernel_compat.py` 预期可直接应用或冲突极小，需阶段四实测验证）。

---

## 四、工具链与现有 CI 流水线审计

1. **工具链**：
   - `realme_gt2pro-AndroidV-kernel-source` 与 `OnePlusOSS` `build.config.common` 均指定 `CLANG_PREBUILT_BIN=prebuilts-master/clang/host/linux-x86/clang-r416183b/bin`。
   - 当前仓库 `manifests/a15/oneplus_10_pro_v.xml` 使用 `clang-r416183c`（revision `0fc3d01a780023469b7acc18c56a9cf5099a6d6c`）与 `kernel/prebuilts/build-tools`（revision `10ab783184f77d3ea15bf666426a7138b0f62bfc`）。
2. **当前仓库（`OnePlus_KernelSU_SUSFS`）与项目目标的关键冲突点**：
   - **机型前缀硬编码限制**：`.github/actions/build-kernel/action.yml` 第 162 行强制校验 `OP_MODEL` 必须以 `OP` 开头，无法直接使用 `RMX3300`。
   - **非 P0 功能默认开启**：`OP10pro.json` 开启了 `opt`、`bbg`、`bbr`、`bbr3`、`ds`、`ntsync`、`ttl`、`ip_set`、`unicode`、`sdp900ma` 及 `blacklist_modules`，且 `action.yml` 无条件注入 `module_overlay`、`gki_ptrace.patch`、`fake_config.patch` 与 `CONFIG_TMPFS_*`、`CONFIG_NET_SCH_*`。这违反“第一阶段先建立原厂基线 -> 再仅集成 KSUN -> 再集成 SUSFS”的准则。
   - **内核版本标识修改**：`action.yml` 第 2003 行强制将 `LOCALVERSION` 设为 `-${ANDROID_VER}-${OP_UNAME}`（`-android12-OP-WILD`），且会覆盖原厂 `KBUILD_BUILD_USER=OnePlus`、`KBUILD_BUILD_HOST=ubuntu-build` 及清零 `.scmversion`。
   - **AnyKernel3 行为**：当前 `WildKernels/AnyKernel3`（`0b46673ae91aee8d60bd6ee257b4d56d3f6a0114`）`do.devicecheck=0`、`block=boot`、只替换 `boot` 中的内核 `Image`（保留设备原有 `ramdisk` 与 `vendor_boot`/`dtbo`），`do.check_boot_version` 仅在构建阶段被 `sed` 改为 `1`。适配 RMX3300 时需开启精确设备校验（`do.devicecheck=1` 并核对 `ro.product.device` / `ro.build.product`）及补充恢复说明。

---

## 五、RMX3300 启动分区与镜像结构分析（已实机核实）

结合 `realme_gt2pro-AndroidV-kernel-source/build.config.msm.waipio`、`Realme-GT-2-PRO/device_oneplus_sm8450-common/BoardConfigCommon.mk` 与 **2026-12-05 真机 `adb shell` 实测数据**：

### 5.1 真机实测系统与分区信息
- `uname -a`：`Linux localhost 5.10.226-android12-9-o-g2acc3c4f9ec8 #1 SMP PREEMPT Mon Sep 15 14:14:25 UTC 2025 aarch64 Toybox`
- `uname -r`：`5.10.226-android12-9-o-g2acc3c4f9ec8`
- `ro.product.device`：**`RE547F`**（重要：原厂系统上报为 `RE547F`，并非 LineageOS 中的 `ferrari`，AnyKernel3 机型检查必须包含 `RE547F` / `RMX3300`）
- `ro.product.model` / `ro.build.product`：`RMX3300`
- `ro.build.fingerprint`：`realme/RMX3300/RE547F:15/AP3A.240617.008/S.22c0249-3e8d9-3e8db:user/release-keys`
- `ro.build.version.release`：`15`
- `ro.build.version.incremental`：`S.22c0249-3e8d9-3e8db`
- `by-name` 启动相关分区实测：
  - `boot_a` (`/dev/block/sde13`) / `boot_b` (`/dev/block/sde43`)
  - `vendor_boot_a` (`/dev/block/sde24`) / `vendor_boot_b` (`/dev/block/sde54`)
  - `dtbo_a` (`/dev/block/sde17`) / `dtbo_b` (`/dev/block/sde47`)
  - `vbmeta_a/b` (`sde16` / `sde46`)、`vbmeta_system_a/b` (`sda7` / `sda8`)、`vbmeta_vendor_a/b` (`sda9` / `sda10`)
  - `vm-bootsys_a/b` (`sde21` / `sde51`)
  - **确认无 `init_boot` 分区**。

### 5.2 GKI 职责划分
- `boot`：存放 GKI 内核 `Image`（header v3/v4）；
- `vendor_boot`：存放 vendor ramdisk、bootconfig 与合并后的 `DTB`；
- `dtbo`：存放设备树覆盖层（含 `ferrari-21631` 硬件描述）；
- `vendor_dlkm`：存放于 `super` 动态分区中（包含厂商外置 `.ko` 驱动模块），因此内核必须保持 `android12-9-o` KMI 与 Oplus ABI 兼容，且绝不可替换或破坏原厂 `vendor_boot` / `dtbo` / `vendor_dlkm`。

### 5.3 真机 `running_kernel.config` 与当前槽位核查（2026-12-05 补充）
- 当前活动槽位：`ro.boot.slot_suffix` = **`_a`**（即当前运行于 `boot_a` / `vendor_boot_a` / `dtbo_a`）。
- 已提取真机运行配置 [running_kernel.config](file:///e:/OnePlus_KernelSU_SUSFS/docs/running_kernel.config)（6740 行 / 5374 项 `CONFIG_*`），与 `OnePlusOSS/android_kernel_common_oneplus_sm8450` (`e0e7c434...`) 的 `arch/arm64/configs/gki_defconfig`（702 项显式配置）逐项比对结果：
  - **702 项显式配置差异数量：`0`（100% 完全一致）**；
  - 编译器实锤为 `Android (7284624, based on r416183b) clang version 12.0.5`（对应清单中的 `clang-r416183b`）；
  - LTO 与 CFI：`CONFIG_LTO_CLANG_FULL=y`、`CONFIG_CFI_CLANG=y`、`CONFIG_CFI_CLANG_SHADOW=y`；
  - Oplus 内核配置项仅 2 项：`CONFIG_OPLUS_FEATURE_STORAGE_IO_METRICS=y`、`CONFIG_OPLUS_FEATURE_FILE_MONITOR=y`；
  - `CONFIG_TRIM_UNUSED_KSYMS=y` 配合内部路径 `abi_symbollist.raw`（无完整 vendor 源码树联合编译时应保持默认不裁剪，避免遗漏 vendor 模块导出符号）；
  - 配置中无 `CONFIG_KSU`，说明当前设备上的 KernelSU-Next `3.4.2-spoofed` 为 **LKM 模块注入方式**，因此这份 `running_kernel.config` 本身即为纯净的原厂 GKI `.config` 基准。

> ⚠️ **待补充真机项**：原厂 `stock_boot.img` 的 `magiskboot unpack` / `unpack_bootimg` header 参数（需 root 备份 `boot_a` 后本地解包查看，用于刷机前最终确认）。

---

## 六、缺口清单与需要确认的事项（进入第二阶段前暂停点）

依据《一、项目目标.md》规则 1、规则 2、规则 6 及第十三章要求，在进入**第二阶段（建立原厂编译基线）**之前，仍需确认以下技术决策与补充项：

### 6.1 关键技术决策（因官方未发布 `5.10.226` 源码）
由于 `realme-kernel-opensource/realme_gt2pro-AndroidV-kernel-source` 停留在 **`5.10.209`**（`15.0.0.110`），而你的系统 `15.0.0.1410(CN01)` 运行 **`5.10.226-android12-9-o-g2acc3c4f9ec8`**（其中 `2acc3c4f9ec8` 为 Realme 内部未公开 commit），请确认第二阶段基线选择方案：
- **方案 A（推荐）**：以 `OnePlusOSS/android_kernel_common_oneplus_sm8450` (`oneplus/sm8450_v_15.0.0_oneplus_10_pro` commit `e0e7c434bc44681d775bec0dfefa8297e76c0d12`, **`5.10.226`**, `KMI_GENERATION=9`) 作为与 `15.0.0.1410` 同子版本与同 Oplus GKI KMI 的内核 `Image` 编译基线（配合 `realme_gt2pro-AndroidV-kernel-source` 核对 `mdmreason_set` 等 Oplus 符号差异，且不引入 P2/P3 魔改，不触碰原厂 `vendor_boot`/`dtbo`/`vendor_dlkm`）。
- **方案 B**：严格使用官方 `realme_gt2pro-AndroidV-kernel-source`（`5.10.209`, commit `0700845c...`）建立基线（存在子版本低于现系统 `5.10.226` 的风险）。

### 6.2 请补充导出真机运行内核配置与启动镜像信息
1. **导出 `/proc/config.gz` 与当前模块列表**（将输出写到可写目录并拉取到本地）：
   ```bash
   adb shell "zcat /proc/config.gz > /data/local/tmp/running_kernel.config"
   adb pull /data/local/tmp/running_kernel.config
   adb shell "getprop ro.boot.slot_suffix; cat /proc/cmdline"
   ```
   （若有 root，可执行 `adb shell "su -c 'lsmod'"` 并备份当前槽位的 `boot` / `vendor_boot` / `dtbo` / `vbmeta`。）
2. **确认 `KernelSU-Next 3.4.2-spoofed` 来源**：请确认你当前设备中的 `3.4.2-spoofed` 是官方 `KernelSU-Next v3.4.2`（`4c706b59...`）配合 SUSFS 伪装，还是特定分支/修改版。
