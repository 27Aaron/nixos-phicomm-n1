# 安装指南

[English](INSTALL.md) · 简体中文 · [返回 README](README.zh-CN.md)

本指南将 NixOS（Btrfs `compress=zstd`）写入斐讯 N1 内置 8 GB eMMC。以下流程已在 **Apple Silicon Mac + OrbStack（`aarch64-linux` NixOS VM）** 全程实测通过：同为 ARM64 架构，无需交叉编译或 QEMU 模拟，直接命中 `cache.nixos.org` 二进制缓存。任何原生 `aarch64-linux` NixOS 主机操作方式一致。

## 引导链原理

斐讯 N1 出厂内置 2015 年的 Amlogic Android U-Boot，不支持 UEFI，也无法直接解析 `extlinux.conf`。本方案从 FAT32 引导分区链式加载主线二段 U-Boot（`u-boot-n1.bin`，U-Boot 2021.07，支持 Distro Boot）：

- **U 盘启动：** 原厂 U-Boot → `s905_autoscript` → `u-boot.ext`（即 `u-boot-n1.bin`）→ `/extlinux/extlinux.conf`（由 NixOS `generic-extlinux-compatible` 维护）
- **eMMC 启动：** 原厂 U-Boot → `emmc_autoscript` → `u-boot.emmc`（即 `u-boot-n1.bin`）→ `/extlinux/extlinux.conf`

## 准备工作

- 斐讯 N1 一台，原厂固件 `<= V2.19`（若 `>= V2.22` 需先通过 fastboot 降级 `bootloader`、`boot` 与 `recovery`）。
- 闲置 U 盘一个（`>= 4 GB`，推荐 8–32 GB，会被清空）。
- 网线一根（建议初次安装时接入路由器方便 SSH）。
- 一台 `aarch64-linux` NixOS 构建机（Apple Silicon Mac 可执行 `orb create nixos nixos`）。
- 若计划使用本仓库的 `emmc` 配置做声明式更新，先将你的 SSH 公钥写入 [`hosts/common.nix`](hosts/common.nix)（或在阶段 2 传入 `--ssh-key`，并在阶段 4 复制 `/root/.ssh/authorized_keys`）。

## 阶段 1：借助 Armbian 初始化 eMMC 分区表与引导

原厂安卓 eMMC 没有标准 MBR 分区表。先通过 `armbian-install` 建立 MBR 分区表、`BOOT_EMMC`（FAT32）分区、`emmc_autoscript` 与 `u-boot-n1.bin`：

1. 前往 [ophub/amlogic-s9xxx-armbian Releases](https://github.com/ophub/amlogic-s9xxx-armbian/releases) 下载 `amlogic_s905d` 服务器版镜像，解压后用 `dd`（`bs=4M`）写入 U 盘。
2. 将 U 盘插到 N1 **靠近 HDMI 的 USB 口**，通过 ADB 触发 U 盘启动：
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot update
   ```
3. 等待 1~2 分钟后 SSH 登录 Armbian（默认 `root` / `1234`），执行：
   ```bash
   armbian-install
   ```
   型号选 **`101`**（Phicomm-N1），文件系统选 **`1`**（ext4，阶段 4 装 NixOS 时会重格为 Btrfs）。
4. 执行 `poweroff`，拔掉 U 盘重新通电，确认 N1 可不插 U 盘独立进入 Armbian。

## 阶段 2：获取或构建 NixOS 启动 U 盘镜像

> [!TIP]
> **OrbStack 避坑：** 部分 USB 2.0 U 盘在 OrbStack 虚拟 xHCI 直通下会触发 SCSI I/O 超时重置。建议在本地 SSD 上下载或构建 `.img.zst` 镜像，再回到 macOS 用原生 `dd` 写入 U 盘。

你可以直接从 [GitHub Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) 下载预构建好的 `nixos-phicomm-n1-usb.img.zst`（默认登录账号 `root`、密码 `phicomm-n1`）；也可以无需 `sudo`、无需 `losetup` 与 Armbian 镜像，在 `aarch64-linux` NixOS 虚拟机（如 `orb -m nixos`）中自行构建：

```bash
nix build .#packages.aarch64-linux.usbImage
```

在宿主机解压并写入 `nixos-phicomm-n1-usb.img.zst`（压缩后约 466 MB）到 U 盘：

```bash
# macOS 示例（将 diskX 替换为你的外部磁盘编号）
diskutil unmountDisk /dev/diskX
zstd -d -c result/sd-image/*.img.zst | sudo dd of=/dev/rdiskX bs=4M status=progress
sync
diskutil eject /dev/diskX
```

> [!WARNING]
> 预构建的 USB 启动镜像默认密码为 `root` / `phicomm-n1`（支持本地控制台与 SSH 登录）。接入不可信网络前请立即修改密码，或在写入 eMMC 时切换为纯 SSH 公钥配置（`emmc`）。

## 阶段 3：从 U 盘启动 NixOS

> [!IMPORTANT]
> **`usb 0` 冲突：** `s905_autoscript` 默认只检查 `usb 0` 上的 `u-boot.ext`。U 盘启动时请拔掉另一个 USB 口的无线键鼠接收器等外设，只留 NixOS U 盘插在靠近 HDMI 的接口，否则可能跳过 U 盘引导。

1. 插上网线和 NixOS 启动 U 盘，给 N1 通电。
2. 在路由器查看 `phicomm-n1` 的 IP，用你的 SSH 公钥免密登录：
   ```bash
   ssh root@<n1-ip>
   ```
3. 验证网卡（`end0`、`wlan0`）和内置 eMMC（Linux 6.18 下为 `/dev/mmcblk1`）：
   ```bash
   uname -a
   ip -br a
   lsblk
   ```

## 阶段 4：写入内置 8 GB eMMC

从 U 盘进入 NixOS 后，内置 eMMC（`/dev/mmcblk1`）处于空闲状态，可直接替换：

1. **在 N1 上整理 `/dev/mmcblk1p1`（`BOOT_EMMC`）并将 `/dev/mmcblk1p2` 格式化为 Btrfs：**
   ```bash
   # 保留 emmc_autoscript 与 u-boot-n1.bin，生成 u-boot.emmc，清理旧 Armbian 文件
   mkdir -p /tmp/check-boot /tmp/n1-uboot-keep
   mount /dev/mmcblk1p1 /tmp/check-boot
   cp /tmp/check-boot/emmc_autoscript /tmp/check-boot/u-boot-n1.bin /tmp/n1-uboot-keep/
   rm -rf /tmp/check-boot/*
   cp /tmp/n1-uboot-keep/* /tmp/check-boot/
   cp /tmp/n1-uboot-keep/u-boot-n1.bin /tmp/check-boot/u-boot.emmc
   umount /tmp/check-boot

   # 将第二分区格式化为启用 zstd 压缩的 Btrfs
   mkfs.btrfs -f -L NIXOS_ROOT /dev/mmcblk1p2
   mkdir -p /mnt
   mount -t btrfs -o compress=zstd,noatime /dev/mmcblk1p2 /mnt
   mkdir -p /mnt/boot
   mount -t vfat /dev/mmcblk1p1 /mnt/boot
   ```

2. **在 `aarch64-linux` 构建机上构建 `emmc` 闭包并流式推入 N1（N1 零编译）：**
   ```bash
   EMMC_SYS=$(nix build .#nixosConfigurations.emmc.config.system.build.toplevel --no-link --print-out-paths)
   echo "$EMMC_SYS"
   nix-store --export $(nix-store -qR "$EMMC_SYS") \
     | ssh root@<n1-ip> 'nix-store --store /mnt --import >/dev/null'
   ```

3. **在 N1 上注册系统 profile、写入 `extlinux.conf`、复制 SSH 公钥并卸载：**
   ```bash
   EMMC_SYS="<上一步输出的 store 路径>"
   mkdir -p /mnt/nix/var/nix/profiles /mnt/etc
   nix-env --store /mnt -p /mnt/nix/var/nix/profiles/system --set "$EMMC_SYS"
   touch /mnt/etc/NIXOS
   NIXOS_INSTALL_BOOTLOADER=1 nixos-enter --root /mnt \
     -c "/nix/var/nix/profiles/system/bin/switch-to-configuration boot"

   mkdir -p /mnt/root/.ssh && chmod 700 /mnt/root/.ssh
   cp /root/.ssh/authorized_keys /mnt/root/.ssh/authorized_keys
   chmod 600 /mnt/root/.ssh/authorized_keys

   sync
   umount -R /mnt
   poweroff
   ```

4. **拔掉 U 盘**，断电重新通电，N1 即独立从内置 8 GB eMMC 启动进入 NixOS。
5. 连接 Wi-Fi（可选）并验收蓝牙与磁盘占用：
   ```bash
   nmcli dev wifi connect "<SSID>" password "<密码>"
   bluetoothctl list
   df -h / /boot
   ```

## 日常远程更新

请勿在 N1 本机编译（2 GB 内存易 OOM），始终在 `aarch64-linux` 构建机上构建并远程推送：

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```
