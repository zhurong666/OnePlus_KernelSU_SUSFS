# RMX3300 编译说明（BUILD）

## 一、编译架构概览

本项目针对 **Realme GT 2 Pro（RMX3300 / `RE547F`）realme UI 6.0 / Android 15** 提供分阶段可复现构建流程：

| 阶段 | `build_stage` | 内容 | 目的 |
| --- | --- | --- | --- |
| 阶段 B（基线） | `baseline` | `OnePlusOSS/android_kernel_common_oneplus_sm8450` (`e0e7c434...`, `5.10.226`) + 原厂 `gki_defconfig` + `-android12-9-o` | 验证纯 GKI 编译基线，不含 Root/SUSFS 与无关魔改 |
| 阶段 C（KSUN） | `kernelsu` | 基线 + `KernelSU-Next`（默认 `47e287fe...` / `33496`，可选 `v3.4.2`）+ `CONFIG_KSU=y` | 独立验证 KernelSU-Next 编译、Manager 识别与设备驱动稳定性 |
| 阶段 D（SUSFS） | `susfs` | KSUN + `simonpunk/susfs4ksu` (`gki-android12-5.10`, `v2.4.0`) + 冲突适配 | 完整 Root + SUSFS 构建，严格要求零 `.rej` 冲突 |

## 二、固定依赖清单

定义在 [manifests/a15/rmx3300_a15_5.10.226.xml](file:///e:/OnePlus_KernelSU_SUSFS/manifests/a15/rmx3300_a15_5.10.226.xml)：
- 内核源码：`OnePlusOSS/android_kernel_common_oneplus_sm8450` @ `e0e7c434bc44681d775bec0dfefa8297e76c0d12`
- 编译工具链：`kernelplatform/prebuilts-master/clang/host/linux-x86` @ `0fc3d01a780023469b7acc18c56a9cf5099a6d6c`（优先使用 `clang-r416183b`）
- 构建辅助工具：`kernel/prebuilts/build-tools` @ `10ab783184f77d3ea15bf666426a7138b0f62bfc`
- 打包模板：`WildKernels/AnyKernel3` @ `0b46673ae91aee8d60bd6ee257b4d56d3f6a0114`（覆盖使用 [anykernel3/rmx3300_anykernel.sh](file:///e:/OnePlus_KernelSU_SUSFS/anykernel3/rmx3300_anykernel.sh)）

## 三、GitHub Actions 触发方式

使用工作流 [.github/workflows/rmx3300-build.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-build.yml)：
1. **手动触发（`workflow_dispatch`）**：在 GitHub Actions 页面选择 `RMX3300 Kernel Build & Release`，建议按顺序依次运行：
   - 第一次：`build_stage = baseline`
   - 第二次：`build_stage = kernelsu`
   - 第三次：`build_stage = susfs`
2. **Push 自动触发**：向 `main` 分支推送上述 RMX3300 配置/脚本变更时自动运行 `baseline` 编译校验。
3. **Tag 发布（`v*`）**：推送如 `v0.1.0-baseline`、`v0.2.0-kernelsu`、`v0.3.0-susfs` 标签时自动生成 Draft Release（含完整 `SHA256SUMS` 与 `build-info.txt`）。

## 四、构建产物说明

每次成功构建在 `rmx3300-<stage>-artifacts` 中输出：
- `Image` / `Image.gz`：ARM64 内核镜像
- `kernel.config`：实际参与编译的完整 `.config`
- `build.log`：完整编译输出日志
- `build-info.txt`：源码 Commit、编译器版本、时间与构建耗时
- `RMX3300-A15-5.10.226-*.zip`：AnyKernel3 刷机包（已配置 `do.devicecheck=1` 校验 `RE547F`/`RMX3300`，且 `patch_vbmeta_flag=0`）
- `SHA256SUMS`：上述全部产物的 SHA256 校验值

## 五、配套 KernelSU-Next 管理器 APK 版本要求

- 本工作流默认集成的 `KernelSU-Next` 提交 `47e287fefcb913606e383d0209a2344f3bb7b333`（`33496`）在 `uapi/supercall.h` 中使用 **`KERNEL_SU_UAPI_VERSION = 6`**。
- 正式 Release `v3.4.2`（`33355`）使用 `KERNEL_SU_UAPI_VERSION = 5`，搭配本内核时会提示“管理器版本 5 过低，请升级至 6 或以上”。
- 刷入本内核后，请从对应提交的 `Build Manager CI`（https://github.com/KernelSU-Next/KernelSU-Next/actions/runs/42608846435 的 `manager-spoofed` 或 `manager`，需 GitHub 登录下载；或 `dev` 分支最新 UAPI 6 CI 产物）获取配套 APK 安装。
- 本仓库亦已提供独立拉取工作流 [rmx3300-fetch-manager.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-fetch-manager.yml) 与复合动作 [action.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/actions/fetch-ksun-manager/action.yml)（Actions 名称：**`RMX3300 Fetch KSUN Manager`**），可在不重新编译内核的情况下直接打包下载配套 `ksun.apk` / `ksun_spoofed.apk`。
