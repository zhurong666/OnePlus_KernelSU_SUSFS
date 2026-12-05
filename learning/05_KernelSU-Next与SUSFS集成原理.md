# 05｜KernelSU-Next 与 SUSFS 集成原理

> 阅读目标：理解 KernelSU 的 LKM 模式和 GKI 内置模式有什么本质区别，以及 SUSFS 补丁是如何同时修改 KernelSU 与 Linux 内核源码的。

---

## 一、LKM 模式 vs GKI 内置模式（为什么不能混在一起？）

很多人知道 KernelSU 既可以“直接修补 `boot.img`”，也可以“刷入内置 KSU 的内核”，但容易忽略它们在底层运行机制上的区别：

| 对比项 | LKM 模式（如你原来的 `3.4.2-spoofed`） | GKI 内置编译模式（本项目 `CONFIG_KSU=y`） |
| --- | --- | --- |
| 内核 `Image` | 保持官方原厂纯内核，不含 KSU 代码 | KSU 代码直接编进 `vmlinux` / `Image` |
| `boot` `ramdisk` | `ksud` 会替换 `/init` 为 `ksuinit`，备份原 `/init` 为 `init.real`，并塞入 `kernelsu.ko` | 只需要原厂 `ramdisk`（即原厂 `/init`），不需要 `ksuinit` 和 `kernelsu.ko` |
| 钩子方式 | 通过 `kprobes` / 动态加载模块挂载 | 编译期直接集成（配合 SUSFS 时采用内联钩子 Inline Hook，不依赖 kprobes） |
| **混用后果** | 若保留了 LKM 的 `ksuinit` + `kernelsu.ko`，却把内核换成了 `CONFIG_KSU=y`，开机时 PID 1 `/init` 会尝试向已有 KSU 的内核重复挂载 `kernelsu.ko`，直接触发冲突或 init 崩溃重启！ |

---

## 二、SUSFS v2.4.0 到底对源码做了哪两层修改？

SUSFS（`simonpunk/susfs4ksu`）的核心作用是在内核层面提供路径隐藏（`SUS_PATH`）、挂载隐藏（`SUS_MOUNT`）、`kstat` 伪造（`SUS_KSTAT`）、`uname`/`bootconfig` 伪造、内存映射隐藏（`SUS_MAP`）等能力。它由 **两部分补丁** 组成：

### 1. 修改 KernelSU 源码：`10_enable_susfs_for_ksu.patch`
- 作用在 `kernel_platform/KernelSU-Next/` 目录下（共改动 32 个文件）；
- 它会关闭 KernelSU 原生基于 `kprobes`/`syscall_hook_manager` 的旧钩子，改由 SUSFS 在内核关键系统调用路径上直接调用 `ksu_*` 内联处理函数，并在 `kernel/Kconfig` 中注入 `menu "KernelSU - SUSFS"` 全部配置项；
- 通过 `WildKernels/kernel_patches/next/susfs_fix_patches/v2.4.0/` 中的 `fix_*.patch`、`overwrite_hook_mode.patch` 和 `ksu_toolkit.patch`，弥合 `KernelSU-Next` 相对于原版 `tiann/KernelSU` 的代码差异，并让管理器正确显示 Hook 模式为 `Inline (SuSFS)`。

### 2. 修改 Linux 5.10 内核源码：`50_add_susfs_in_gki-android12-5.10.patch`
- 先将 `fs/susfs.c` 等核心文件与 `include/linux/susfs*.h` 头文件复制到内核源码树；
- 修改 27 个内核核心文件（涉及 `fs/namei.c`、`fs/namespace.c`、`fs/proc/task_mmu.c`、`fs/stat.c`、`fs/readdir.c`、`kernel/kallsyms.c`、`kernel/sys.c`、`security/selinux/` 等）。

### 3. 为什么还需要 `apply_kernel_compat.py`（两阶段兼容框架）？
因为 `50_add_susfs_in_gki-android12-5.10.patch` 是按较新的 `android12-5.10` 小版本上下文制作的，直接打到不同厂商或旧小版本（如 `5.10.209` / `5.10.226`）时，常出现几行函数签名或头文件差异。本仓库自带的 [apply_kernel_compat.py](file:///e:/OnePlus_KernelSU_SUSFS/scripts/kernel_fix_patches/apply_kernel_compat.py) 在此发挥了两阶段作用：
- **Stage 1（补丁前）**：暂时调整上下文或补充前置声明，使 `50_add_susfs...patch` 能够 0 `.rej` 应用；
- **Stage 2（补丁后）**：针对 `android12-5.10` 的实际内核源码完成 API 签名修正，例如：
  - `namei-set-nameidata-3arg`：把 4 参数 `set_nameidata(..., NULL)` 改回 5.10 实际的 3 参数版本；
  - `old-kernel-show-pad-return`：`task_mmu.c` 缺少 `show_pad:` 标签时替换为 `return 0;`；
  - `vma-pad-start-fallback`：旧树无 `pgsize_migration.c` 时注入 `VMA_PAD_START` 回退宏，防止链接报未定义符号错误。

---

## 三、为什么必须“严禁忽略 `.rej`”？

`patch` 命令在上下文不匹配时，默认会把失败的改动块保存为 `*.rej` 文件，但自身仍可能继续往后打其他文件的补丁。如果脚本里加了 `|| true` 却不回头校验 `.rej` 是否全部被解决，就会出现：**表面上编译过去了，实际上某个文件最关键的安全检查或变量初始化根本没打进去**——轻则功能失效、重则空指针 Kernel Panic。

因此 [apply_susfs.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/apply_susfs.sh#L74-L106) 在 KernelSU-Next 与内核树两步打补丁后都加入了硬性检查：只要发现任何残留的 `.rej` 文件，立刻打印内容并终止构建。

---

## 四、为什么内核升级到 `47e287fe`（`33496`）后，管理器 APK 也必须配套？

KernelSU-Next 的内核驱动与用户态管理器 APK 之间通过 `uapi/supercall.h` 中的 **`KERNEL_SU_UAPI_VERSION`** 做握手校验：
- 正式 Release `v3.4.2`（`4c706b59...` / `33355`）使用 **`KERNEL_SU_UAPI_VERSION = 5`**；
- 本项目为了匹配 `SUSFS v2.4.0` 而锁定的 `47e287fe...`（`33496`，`2026-11-09`）已将 **`KERNEL_SU_UAPI_VERSION` 升至 `6`**。

如果手机端仍保留 `v3.4.2` 的旧版管理器 APK，内核成功启动并正常回应 supercall 后，App 会提示 **`当前 KernelSU 管理器版本 5 过低，请将管理器版本升级至 6 或以上`**。此时无需重编内核，只需安装对应提交（如 `Build Manager CI` run `42608846435` 中的 `manager` 或 `manager-spoofed`）构建出的 UAPI `6` 管理器 APK 即可。

---

**下一篇**：[06_踩坑复盘与实机排障手册.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/06_踩坑复盘与实机排障手册.md) —— 完整复盘本项目踩过的 9 个坑以及实战排查方法。
