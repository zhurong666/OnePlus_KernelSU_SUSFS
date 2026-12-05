# RMX3300（Realme GT 2 Pro）原厂备份与救砖恢复指南（RECOVERY）

> ⚠️ **硬性安全原则**：在刷入任何自编译内核或 AnyKernel3 ZIP 前，**必须先在当前可开机的系统下完整备份原厂分区镜像并校验 SHA256**。本项目所有产物均不会修改 `vendor_boot`、`dtbo`、`vbmeta` 或 `userdata`。

---

## 一、已实机确认的分区布局（`RMX3300_15.0.0.1410`）

- 设备为 **A/B 分区架构**，**不存在 `init_boot` 分区**：
  - `boot_a` (`/dev/block/sde13`)、`boot_b` (`/dev/block/sde43`)
  - `vendor_boot_a` (`/dev/block/sde24`)、`vendor_boot_b` (`/dev/block/sde54`)
  - `dtbo_a` (`/dev/block/sde17`)、`dtbo_b` (`/dev/block/sde47`)
  - `vbmeta_a/b`、`vbmeta_system_a/b`、`vbmeta_vendor_a/b`

---

## 二、刷机前原厂镜像备份（已 Root 设备）

1. 查询当前活动槽位（例如 `_a` 或 `_b`）：
   ```bash
   adb shell getprop ro.boot.slot_suffix
   ```
2. 备份当前活动槽位关键镜像到 `/sdcard/stock_backup/` 并拉取到电脑（以 `_a` 为例，若为 `_b` 请替换后缀）：
   ```bash
   adb shell "su -c 'mkdir -p /sdcard/stock_backup'"
   adb shell "su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/stock_backup/stock_boot.img bs=4096'"
   adb shell "su -c 'dd if=/dev/block/by-name/vendor_boot_a of=/sdcard/stock_backup/stock_vendor_boot.img bs=4096'"
   adb shell "su -c 'dd if=/dev/block/by-name/dtbo_a of=/sdcard/stock_backup/stock_dtbo.img bs=4096'"
   adb shell "su -c 'dd if=/dev/block/by-name/vbmeta_a of=/sdcard/stock_backup/stock_vbmeta.img bs=4096'"
   adb pull /sdcard/stock_backup ./stock_backup
   ```
3. 在电脑端生成备份校验文件：
   ```powershell
   Get-FileHash .\stock_backup\*.img -Algorithm SHA256
   ```

---

## 三、刷入异常 / 黑屏重启时的恢复步骤

如果刷入测试内核后出现黑屏、卡第一屏或无限重启：

1. 长按 **电源键 + 音量减**（或通过组合键）强制进入 **Bootloader / Fastboot 模式**。
2. 确认当前活动槽位：
   ```bash
   fastboot getvar current-slot
   ```
3. 仅恢复对应槽位的原厂 `boot` 分区（因 AnyKernel3 只修改了 `boot`）：
   ```bash
   # 若 current-slot 为 a
   fastboot flash boot_a stock_boot.img
   # 若 current-slot 为 b
   fastboot flash boot_b stock_boot.img
   ```
4. 重启设备：
   ```bash
   fastboot reboot
   ```
5. 仅在确认曾意外改动过 `vendor_boot` / `dtbo` 时，才按相同槽位恢复：
   ```bash
   fastboot flash vendor_boot_a stock_vendor_boot.img
   fastboot flash dtbo_a stock_dtbo.img
   ```
   **切勿随意擦除 `userdata` 或覆盖 `vbmeta`。**
