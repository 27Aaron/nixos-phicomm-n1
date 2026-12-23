# 排障与串口调试手册

[English Troubleshooting Guide (debug.md)](./debug.md)

## 1. 原厂固件 `>= V2.22` 降级说明

原厂安卓固件 `<= V2.19` 可直接通过 `adb shell reboot update` 从 U 盘引导 Linux。

若固件版本 `>= V2.22`（如 `V2.25`、`V2.28`），官方关闭了直接进入线刷/引导的权限，需先降级 `bootloader`、`boot`、`recovery` 分区：

1. 在 N1 安卓界面连续点击版本号 4 次开启 ADB 调试。
2. 用双公头 USB 线连接电脑与 N1 **靠近 HDMI 的 USB 口**。
3. 进入 fastboot 刷入社区 `V2.19` 降级分区镜像：
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot fastboot
   fastboot flash bootloader bootloader.img
   fastboot flash boot boot.img
   fastboot flash recovery recovery.img
   fastboot reboot
   ```

## 2. U 盘启动黑屏 / 进不了系统排查

按以下顺序排查：

1. **拔掉其他 USB 外设**：如果另一个 USB 口插了无线键鼠接收器或 USB Hub，U-Boot（`boot_targets=romusb usb0 ...`）可能把 U 盘识别成 `usb 1` 而跳过启动。请拔掉所有其他 USB 设备，仅保留 NixOS U 盘插在靠近 HDMI 的接口。
2. **确认是否已无头启动成功**：插上网线，去路由器 DHCP 列表看是否出现 `phicomm-n1`。如果 SSH 能连上，说明系统已正常启动，只是显示器未同步信号（可尝试在 `boot.kernelParams` 加上 `video=HDMI-A-1:1920x1080@60e`）。
3. **首次启动长时间停在 `Grow the root partition and filesystem to fill the SD card`**：这是 `resize2fs` 正在把 ext4 根分区扩容到整个 U 盘空间。32 GB 及以上或写速较慢的 USB 2.0 U 盘可能需要 **1～3 分钟以上**，并非卡死，请耐心等待且不要断电。
4. **核对 `BOOT` 分区引导文件**：把 U 盘插回电脑，确认 FAT32 第一分区根目录存在 `aml_autoscript`、`s905_autoscript` 和 `u-boot.ext`，且没有残留的 Armbian `boot.scr` 或 `uEnv.txt`。
5. **核对 `extlinux.conf`**：确认 `extlinux/extlinux.conf`（位于 FAT32 `/boot` 或第二分区 ext4 `/boot/extlinux/extlinux.conf`）存在，且其中的 `LINUX`、`INITRD`、`FDT` 路径正确指向 `meson-gxl-s905d-phicomm-n1.dtb`。

## 3. UART 串口调试（USB-TTL）

如果在联网前就卡死，可拆机接一根 **3.3V** USB-TTL 串口线到 N1 主板上的 UART 焊盘：

- **接线**：`TX -> RX`、`RX -> TX`、`GND -> GND`（**切勿接 3.3V/5V VCC 供电脚**）。
- **串口参数**：`115200 8N1`，无硬件流控（对应内核 `ttyAML0`）。
- **macOS / Linux 连接**：
  ```bash
  screen /dev/tty.usbserial-* 115200
  # 或
  picocom -b 115200 /dev/ttyUSB0
  ```

开机在 U-Boot 倒计时按任意键中断引导，可手动检查分区与文件：

```text
usb start
fatls usb 0:1 /
ext4ls usb 0:2 /boot/extlinux
```

## 4. Wi-Fi 与蓝牙排障

```bash
# 检查内核驱动与固件加载日志
dmesg | grep -iE 'brcm|hci|ttyAML|serial0'

# 检查 Wi-Fi 网卡与扫描
ip -br a
nmcli dev status
nmcli dev wifi list

# 检查蓝牙控制器（依赖内置的 uart_A 设备树 Overlay）
ls -la /sys/class/bluetooth
systemctl status bluetooth --no-pager
bluetoothctl show
```

- **有线网卡随机 MAC**：主线二级 U-Boot（`u-boot-n1.bin`）每次冷启都会为 `end0` 生成随机本地管理 MAC。硬件模块会自动将其替换为基于 `/proc/device-tree/serial-number`（或 `/etc/machine-id`）派生的单机持久化斐讯 OUI（`fc:7c:02`）MAC；如需使用机身底部贴纸的出厂 MAC，可设置 `hardware.phicommN1.ethernet.macAddress`。
- **Wi-Fi MAC 冲突**：NVRAM 模板默认包含通用树莓派占位 MAC（`b8:27:eb:74:f2:6c`）。未设置 `hardware.phicommN1.wifi.macAddress` 时，udev 规则会自动将其替换为与有线配对（`+1`）的单机持久化斐讯 OUI（`fc:7c:02`）MAC，无论是否使用 NetworkManager 均可被路由器正常识别为斐讯厂商；如需固定使用底部贴纸的原厂 MAC，可显式设置 `hardware.phicommN1.wifi.macAddress`。
- **看不到 `hci0` 蓝牙设备**：检查 `/proc/device-tree/soc/bus@c1100000/serial@84c0/status` 是否为 `okay`（启用 `hardware.phicommN1.bluetooth.enable = true` 时由 `phicomm-n1-bluetooth` Overlay 自动注入）。

## 5. 8GB eMMC 空间维护与救援

### 清理空间

```bash
df -h / /boot
btrfs filesystem usage -h /
nix-collect-garbage -d
```

建议保持 `boot.loader.generic-extlinux-compatible.configurationLimit` 为 `2` 或 `3`，避免 `510 MB` 的 `/boot` 分区被旧内核填满。

### eMMC 启动异常时的 U 盘救援

由于 N1 引导顺序优先检查 U 盘（`u-boot.ext`）再走内置 eMMC（`u-boot.emmc`）：

1. 插上可启动的 NixOS U 盘通电开机。
2. 挂载内置 eMMC（主线 6.18 / 7.3 下为 `mmcblk1`）：
   ```bash
   mkdir -p /mnt
   mount -t btrfs -o compress=zstd /dev/mmcblk1p2 /mnt
   mount -t vfat /dev/mmcblk1p1 /mnt/boot
   ```
3. 检查或回滚 `/mnt/boot/extlinux/extlinux.conf`，或通过 `nixos-enter --root /mnt` 重新执行 `switch-to-configuration boot`。
