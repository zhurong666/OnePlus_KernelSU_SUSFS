# 04｜GitHub Actions 自动化编译体系

> 阅读目标：看懂本项目从代码拉取、环境配置、跨平台编译、P0 质量检查到打出可追溯刷机包的全流程实现。

---

## 一、为什么强调“版本固定”与“可复现构建”？

很多教程里的编译脚本习惯写 `git clone --depth=1` 拉取某个仓库的 `main` 或 `dev` 分支。这种写法最大的隐患是：**今天能编过、能开机，下周上游合入一次提交就突然报错或冲突了，且无法回溯到底用的是哪一版源码**。

因此我们在 [manifests/a15/rmx3300_a15_5.10.226.xml](file:///e:/OnePlus_KernelSU_SUSFS/manifests/a15/rmx3300_a15_5.10.226.xml) 与 [rmx3300-build.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-build.yml) 中把所有核心依赖全部锁定为 **40 位完整 Git Commit SHA**：

- 内核主源码：`OnePlusOSS/android_kernel_common_oneplus_sm8450` @ `e0e7c434bc44681d775bec0dfefa8297e76c0d12`
- Oplus 模块辅助仓：`OnePlusOSS/android_kernel_modules_and_devicetree_oneplus_sm8450` @ `877203a7cf9b79973d44a9db716490f95d820110`（仅用于提供 `drivers/soc/oplus/storage` 符号链接目标，不编译/不打包其 DTB/DTBO）
- Clang 工具链：`kernelplatform/prebuilts-master/clang/host/linux-x86` @ `0fc3d01a780023469b7acc18c56a9cf5099a6d6c`
- 构建辅助工具：`kernel/prebuilts/build-tools` @ `10ab783184f77d3ea15bf666426a7138b0f62bfc`
- AnyKernel3：`WildKernels/AnyKernel3` @ `0b46673ae91aee8d60bd6ee257b4d56d3f6a0114`
- KernelSU-Next：`47e287fefcb913606e383d0209a2344f3bb7b333`（`33496`，匹配 `v2.4.0`；纯 KSU 基线测试也支持传 `v3.4.2` 的 `4c706b59...`）
- SUSFS：`5436438b5cc77f146e04f71070da153dabe17a9d`（`gki-android12-5.10` `v2.4.0`）
- 补丁修复集：`WildKernels/kernel_patches` @ `b6690c6c66a05f873faf460daaaac1c84de9d720`

---

## 二、流水线 7 个模块化脚本的设计逻辑

为了方便单独调试和阅读，[rmx3300-build.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-build.yml) 把构建过程拆分为 `scripts/rmx3300/` 下的 7 个独立脚本：

1. **[fetch_sources.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/fetch_sources.sh)**（下载与源码校验）
   - 并行从 GitHub / CodeLinaro 拉取 manifest 中的压缩包（如果在 Fork 仓库中存在 `toolchain-cache` Release 则优先命中加速，不存在则自动直连源站下载，避免原仓库因未镜像工具链而直接报错退出）。
   - 拉取后强制校验 `Makefile` 版本必须为 `5.10.226`，且 `drivers/soc/oplus/storage/Kconfig` 符号链接目标必须存在。
2. **[apply_ksu.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/apply_ksu.sh)**（集成 KernelSU-Next）
   - 仅当 `BUILD_STAGE` 为 `kernelsu` 或 `susfs` 时，在 `common/drivers/` 下建立 `kernelsu` 软链接并注入 `Makefile` 与 `Kconfig`，自动计算并更新 `DKSU_VERSION`。
3. **[apply_susfs.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/apply_susfs.sh)**（集成 SUSFS v2.4.0）
   - 仅在 `susfs` 阶段运行，严格执行“有任意未解决的 `.rej` 立刻中断”，绝不允许带着补丁错误强行编下去。
4. **[configure.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/configure.sh)**（生成 `.config`）
   - **关键约束**：必须导出与 `build.sh` 完全一致的交叉编译环境变量（尤其是 `CROSS_COMPILE=aarch64-linux-gnu-`、`LD=ld.lld`、`AR=llvm-ar`、`NM=llvm-nm` 等），确保 Kconfig 里的 `$(as-instr,...)` / `$(cc-option,...)` 探测在 ARM64 目标下执行（否则会退化成宿主 `x86_64` 探测，导致 `ARM64_MTE`、`SHADOW_CALL_STACK`、`KASAN_HW_TAGS`、`LTO_CLANG`、`CFI_CLANG` 全部静默失效）；
   - 先运行 `make O=out gki_defconfig`；
   - 用内核自带 `./scripts/kconfig/merge_config.sh` 合并 [config/rmx3300_baseline.fragment](file:///e:/OnePlus_KernelSU_SUSFS/config/rmx3300_baseline.fragment)（写入 `CONFIG_LOCALVERSION="-android12-9-o"` 并关闭 `LOCALVERSION_AUTO`）；
   - 按 `LTO_MODE`（`thin` / `full` / `none`，对应 `LTO_CLANG_THIN` / `LTO_CLANG_FULL` / `LTO_NONE`）和 `BUILD_STAGE` 开关 `CONFIG_KSU`、`CONFIG_KSU_SUSFS*`，执行 `make O=out olddefconfig` 后立即强校验 `CONFIG_KASAN_HW_TAGS=y`、禁用 `CONFIG_KASAN_GENERIC`、`CONFIG_SHADOW_CALL_STACK=y`、`CONFIG_CFI_CLANG=y` 等关键标志。
5. **[build.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/build.sh)**（跨平台编译）
   - 必须使用原厂 `build.config.common` 指定的 **`clang-r416183b`**，开启 `ARCH=arm64`、`CROSS_COMPILE=aarch64-linux-gnu-`、`LLVM=1`、`LLVM_IAS=1`、`PAHOLE` 与 `ld.lld`。
   - 为什么不能随便换用系统最新的 Clang 18/19？因为 `linux-5.10` 内核源码中的老式汇编语法、CFI 校验与内联规则往往针对 Clang 12 编写，换新 Clang 会产生大量 `-Werror` 编译中断。
   - 同时编译 `Image`（AnyKernel3 与 RMX3300 `boot` 使用的未压缩镜像）与 `Image.gz`，记录完整 `build.log`。
6. **[verify.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/verify.sh)**（P0 自动化门禁）
   - 在打包前强制检查 5 道关口：
     1. 整个源码树不能存在任何 `.rej` 冲突文件；
     2. `out/.config` 必须包含 `CONFIG_LOCALVERSION="-android12-9-o"`、`CONFIG_OPLUS_FEATURE_STORAGE_IO_METRICS=y`、`CONFIG_OPLUS_FEATURE_FILE_MONITOR=y`，且 `CONFIG_KSU` / `CONFIG_KSU_SUSFS` 必须与当前阶段严格对应；
     3. `out/.config` 必须启用 `CONFIG_KASAN_HW_TAGS=y`（严禁 `CONFIG_KASAN_GENERIC=y`）、`CONFIG_SHADOW_CALL_STACK=y`、`CONFIG_ARM64_PTR_AUTH=y`、`CONFIG_ARM64_MTE=y` 以及非 `none` 模式下的 `CONFIG_LTO_CLANG=y` / `CONFIG_CFI_CLANG=y` / `CONFIG_CFI_CLANG_SHADOW=y`；
     4. `out/build.log` 不允许出现 `Restart config...`、`Error in reading or end of file.` 或 `Detected assembler with broken .inst`；
     5. `Image` 必须是合法 ARM64 可执行内核镜像且体积大于 6 MB，`Image.gz` 也必须存在，且 `strings Image` 必须包含 `Linux version 5.10.226-android12-9-o`。
7. **[package.sh](file:///e:/OnePlus_KernelSU_SUSFS/scripts/rmx3300/package.sh)**（产物归档与签名校验）
   - 收集 `Image`、`Image.gz`、`kernel.config`、`build.log`；
   - 生成记录完整编译器版本、源码/KSU/SUSFS Commit 与构建耗时的 `build-info.txt`；
   - 结合 [rmx3300_anykernel.sh](file:///e:/OnePlus_KernelSU_SUSFS/anykernel3/rmx3300_anykernel.sh) 打出刷机包 ZIP；
   - 运行 `sha256sum ./* > SHA256SUMS`。

---

## 三、如何读懂编译日志（排查编译问题的核心技巧）

- **`HOSTCC` vs `CC`**：`HOSTCC` 编译的是运行在 GitHub Ubuntu 服务器（x86_64）上的辅助工具（例如 `scripts/kconfig/conf`），`CC` 才是交叉编译进手机 ARM64 内核的代码；
- **`Kconfig` 阶段报错**：通常是缺失子目录或 Kconfig `source` 路径找不到（如之前遇到的 `drivers/soc/oplus/storage/Kconfig`）；
- **`MODPOST` / `LTO` 阶段报错**：多为符号未导出、CFI 类型签名不匹配或补丁破坏了函数声明；
- **`verify.sh` 报错**：说明编译本身完成了，但关键配置没真正编进去（例如某个 `CONFIG_KSU_SUSFS_*` 因依赖不满足被 `olddefconfig` 自动关闭了）。

---

## 四、独立拉取配套管理器 APK 的工作流

为了避免每次只需获取与内核同源的 KernelSU-Next 管理器 APK（如 `UAPI 6` 对应的 `manager.apk` / `manager-spoofed.apk`）时都要等十分钟重编一次内核，仓库额外拆分了一个轻量工作流与复合动作：

- **复合动作**：[action.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/actions/fetch-ksun-manager/action.yml)（`.github/actions/fetch-ksun-manager/action.yml`）
  - 接收 `ksu_ref`（支持 40 位 Commit SHA、分支或 Tag，默认 `47e287fefcb913606e383d0209a2344f3bb7b333`），通过 `gh api` 自动解析出完整 Commit SHA；
  - 调用上游共用的 `nullptr-t-oss/composite_actions/fetch_ksu_manager@main`，从 `KernelSU-Next/KernelSU-Next` 的 `Build Manager CI` 精准拉取对应构建的 APK；
  - 校验 `.apk` 文件非空并生成 `SHA256SUMS`。
- **独立工作流**：[rmx3300-fetch-manager.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-fetch-manager.yml)（Actions 名称：**`RMX3300 Fetch KSUN Manager`**）
  - 手动点击 `Run workflow` 后约十几秒即可完成，产物上传为 `rmx3300-ksun-manager-artifacts`（不改动 [rmx3300-build.yml](file:///e:/OnePlus_KernelSU_SUSFS/.github/workflows/rmx3300-build.yml)，也不会在 `push` 时误触发内核编译）。

---

**下一篇**：[05_KernelSU-Next与SUSFS集成原理.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/05_KernelSU-Next与SUSFS集成原理.md) —— 搞懂 Root 与隐藏补丁在内核里到底改了什么、版本之间为什么会冲突。
