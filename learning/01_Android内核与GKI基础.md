# 01｜Android 内核与 GKI 2.0 基础知识

> 阅读目标：理解为什么 Android 15 手机仍运行 `android12-5.10` 内核，搞懂 GKI 2.0 架构中内核镜像与厂商驱动模块是如何解耦并协同工作的。

---

## 一、为什么 Android 15 手机用的是 `android12-5.10` 内核？

很多初学者容易把 **Android 系统版本（OS Version）** 和 **Android 通用内核分支（ACK，Android Common Kernel）** 混为一谈：

- **Android 系统版本（12 / 13 / 14 / 15）**：指用户态框架（ART、Framework、HAL、realme UI 6.0 等）的版本。RMX3300 出厂时搭载 Android 12，官方后续把系统升级到了 Android 15。
- **ACK 内核分支（`android12-5.10`）**：指这台设备出厂认证时绑定的 Google 通用内核主线 + SoC BSP 基线。只要厂商不更换底层 BSP，后续大版本系统 OTA 升级依然沿用同一个 `android12-5.10` 分支（只是不断合入 LTS 安全补丁，将小版本号从 `5.10.66` → `5.10.136` → `5.10.168` → `5.10.209` → `5.10.226`）。

### 如何看懂 `5.10.226-android12-9-o-g2acc3c4f9ec8`？
这是你真机 `uname -r` 返回的完整版本串，拆开每一段都有明确含义：

| 片段 | 含义 | 说明 |
| --- | --- | --- |
| `5.10.226` | Linux 主版本.次版本.修订号 | 来自内核根目录 `Makefile` 的 `VERSION` / `PATCHLEVEL` / `SUBLEVEL` |
| `android12` | ACK 分支代号 | 来自 `build.config.common` 中的 `BRANCH=android12-5.10` |
| `9` | `KMI_GENERATION` | 内核模块接口世代号（同一个 `android12-9` 代表 KMI ABI 保持兼容） |
| `o` | Oplus（OPPO/一加/真我）标识 | 来自 `scripts/setlocalversion` 中的 `oki_infix=o` |
| `g2acc3c4f9ec8` | Git Commit 短哈希 | 对应 Realme 内部编译时源码仓库的提交（加了 `-g` 前缀） |

---

## 二、什么是 GKI 2.0？为什么它把一切拆开了？

在传统的老旧 Android 内核时代，一块内核镜像（`Image.gz-dtb`）把 Linux 核心、高通驱动、厂商屏幕/触摸/充电/指纹驱动、设备树全打包在一起。

从 Linux 5.10 开始的 **GKI 2.0（Generic Kernel Image）** 将其拆分成清晰的三层：

1. **核心通用内核（`boot` 分区中的 `Image`）**
   - 只包含通用 Linux 内核 + 极少数必须内建的驱动（例如 Oplus 存储监控 `oplus/storage`）。
   - **不含** 屏幕、触摸、相机、Wi-Fi、快充等外设驱动，也 **不含** 设备树（DTB）。
2. **厂商启动镜像与设备树（`vendor_boot` 与 `dtbo` 分区）**
   - `vendor_boot` 存放 `vendor_ramdisk`（早期加载的驱动模块和初始化配置）、`bootconfig` 与基础 `DTB`；
   - `dtbo` 存放针对具体机型的硬件描述覆盖层（例如 RMX3300 `ferrari-21631` 的屏幕、充电芯片、传感器节点）。
3. **动态厂商驱动模块（`vendor_dlkm` 等逻辑分区中的 `.ko` 文件）**
   - 开机后由用户态/init 按顺序加载数百个 `.ko` 内核模块（在你的机器上 `lsmod` 一共加载了 510+ 个 `.ko`，包括 `msm_drm`、`camera`、`qca6490`、`oplus_chg_v2`、`oplus_bsp_sched_assist` 等）。

> **核心结论**：因为原厂硬件驱动全部在 `vendor_boot`、`dtbo` 和 `vendor_dlkm` 里，**我们刷机时绝对不要去覆盖他人的 DTB/DTBO 或 `vendor_boot`**，只需要替换兼容的内核 `Image` 即可！

---

## 三、KMI 与 `MODVERSIONS`：为什么“同版本号”的纯 AOSP 内核还是黑屏？

既然 `boot` 里只有通用 `Image`，为什么我们刷入 `WildKernels/GKI_KernelSU_SUSFS` 同样是 `5.10.226-android12` 的预编译包，手机还是黑屏重启？

原因在于 **KMI（Kernel Module Interface）符号契约**：

1. **符号依赖**：`vendor_dlkm` 里的 Oplus 私有模块（如 `oplus_bsp_sched_assist`、`oplus_bsp_hybridswap_zram`、`oplus_bsp_midas`、`oplus_security_guard`）在加载时，需要向内核 `vmlinux` 请求特定的函数与结构体导出符号（`EXPORT_SYMBOL` / `EXPORT_SYMBOL_GPL`），并且依赖内核结构体（如 `task_struct`、`mm_struct`）中预留的 `ANDROID_KABI_RESERVE` / Oplus KABI 字段偏移。
2. **CRC 校验（`CONFIG_MODVERSIONS=y`）**：在 [running_kernel.config](file:///e:/OnePlus_KernelSU_SUSFS/docs/running_kernel.config#L790) 中可以看到原厂开启了 `CONFIG_MODVERSIONS=y` 和 `CONFIG_ASM_MODVERSIONS=y`。内核在编译时会给每个导出符号生成 CRC 校验值；如果新编译的 `Image` 缺少 Oplus 补丁、结构体布局偏移变了、或者某个必需符号没导出，`.ko` 模块就会拒绝加载，导致显示/存储/调度关键模块失效，最终直接触发内核 Panic 或看门狗重启。
3. **因此**：RMX3300（realme UI 6.0）必须基于带有 **Oplus KABI 扩展与 `oplus/storage` 等必需支持** 的源码（如官方源码或同源的 `OnePlusOSS` 树），而不能直接套用纯 AOSP GKI 或面向 LineageOS（使用完全另一套开源模块）的内核。

---

**下一篇**：[02_RMX3300设备与启动分区剖析.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/02_RMX3300设备与启动分区剖析.md) —— 了解如何从真机与二进制镜像层面看清 RMX3300 的每一个启动细节。
