# RMX3300（Realme GT 2 Pro）内核移植与编译学习指南

本目录整理了从零适配 **Realme GT 2 Pro（RMX3300 / `RE547F`）realme UI 6.0（Android 15）专用 KernelSU-Next + SUSFS 内核** 过程中的全部基础知识、工程决策依据、实战工具链原理以及真实踩坑复盘。

文章按从底层原理到实战排障的顺序编排，建议按编号依次阅读：

| 章节 | 文件 | 核心主题 |
| --- | --- | --- |
| 第 1 篇 | [01_Android内核与GKI基础.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/01_Android内核与GKI基础.md) | 理解 Android 版本与 ACK/KMI 的关系、GKI 2.0 分区职责、符号导出与 ABI 契约 |
| 第 2 篇 | [02_RMX3300设备与启动分区剖析.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/02_RMX3300设备与启动分区剖析.md) | RMX3300 真机属性、A/B 槽位机制、Header v4 `boot.img` 与 `ramdisk` CPIO 二进制结构 |
| 第 3 篇 | [03_源码审计与基线选择方法论.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/03_源码审计与基线选择方法论.md) | 如何对比官方开源树、`OnePlusOSS` 与第三方树，并用 `/proc/config.gz` 验证基线 |
| 第 4 篇 | [04_GitHub_Actions自动化编译体系.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/04_GitHub_Actions自动化编译体系.md) | Repo Manifest 版本固定、Clang 工具链、`gki_defconfig` 裁剪与流水线门禁设计 |
| 第 5 篇 | [05_KernelSU-Next与SUSFS集成原理.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/05_KernelSU-Next与SUSFS集成原理.md) | LKM 与内置 GKI 模式的区别、`v2.4.0` 补丁机制与冲突审计思路 |
| 第 6 篇 | [06_踩坑复盘与实机排障手册.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/06_踩坑复盘与实机排障手册.md) | 本项目完整踩坑记录（8 个真实故障）与 `pstore`/解包/`IKCONFIG` 比对/Fastboot 救砖方法 |
| 第 7 篇 | [07_完整开发对话实录.md](file:///e:/OnePlus_KernelSU_SUSFS/learning/07_完整开发对话实录.md) | 本会话全过程问答实录（按轮次与时间戳导出，含各阶段工具执行摘要） |

---

### 相关工程参考文档（`docs/`）
- 源码调查报告：[docs/SOURCE_AUDIT.md](file:///e:/OnePlus_KernelSU_SUSFS/docs/SOURCE_AUDIT.md)
- 编译与产物说明：[docs/BUILD.md](file:///e:/OnePlus_KernelSU_SUSFS/docs/BUILD.md)
- 补丁与提交记录：[docs/PATCH_LOG.md](file:///e:/OnePlus_KernelSU_SUSFS/docs/PATCH_LOG.md)
- 原厂备份与救砖指南：[docs/RECOVERY.md](file:///e:/OnePlus_KernelSU_SUSFS/docs/RECOVERY.md)
