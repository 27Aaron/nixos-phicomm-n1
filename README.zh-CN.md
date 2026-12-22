# nixos-phicomm-n1

[English Documentation (README.md)](./README.md)

面向 **斐讯 N1（Amlogic S905D）** 的声明式 NixOS 硬件支持模块、精简 BCM43455 固件包与实测可用的内置 8GB eMMC 安装指南。

已在 Linux 主线内核 `6.18`（`nixos-unstable`）实机验证通过：拔掉 U 盘独立从内置 8GB eMMC 启动，Btrfs `compress=zstd` 根分区仅占用约 **730 MB / 6.5 GB**。

## 硬件支持状态

| 硬件 | 状态 | 说明 |
|---|---|---|
| CPU / 内存 | 已验证 | Amlogic S905D（`aarch64-linux`），2GB DDR3 + zram |
| 千兆有线网卡 | 已验证 | 主线设备树 `amlogic/meson-gxl-s905d-phicomm-n1.dtb`（`end0`，IPv4 + IPv6） |
| 内置 8GB eMMC | 已验证 | 主线 6.18 下设备名为 `/dev/mmcblk1`；配合 Btrfs `compress=zstd` 仅占约 730 MB |
| USB 2.0 | 已验证 | 支持 U 盘引导、根分区与 USB 外设 |
| HDMI 控制台 | 已验证 | 原生 `tty0` 控制台输出 |
| Wi-Fi（BCM43455） | 已验证 | 从 `pkgs.raspberrypiWirelessFirmware` 提取的约 680 KB 精简固件（支持 2.4G / 5G），支持按机自定义真实 MAC |
| 蓝牙（BCM43455） | 已验证 | 内置纯 Nix Device Tree Overlay 启用 `uart_A` + `brcm,bcm43438-bt`，自动加载 `BCM4345C0.hcd`（`hci0`） |

## 引导链原理

斐讯 N1 出厂内置 2015 年的 Amlogic Android U-Boot，不支持 UEFI，也无法直接解析 `extlinux.conf`。本方案通过原厂引导链式加载主线二段 U-Boot（`u-boot-n1.bin`，U-Boot 2021.07，支持 Distro Boot）：

- **U 盘启动**：原厂 U-Boot → `s905_autoscript` → `u-boot.ext`（即 `u-boot-n1.bin`）→ `/extlinux/extlinux.conf`（由 NixOS `generic-extlinux-compatible` 自动维护）
- **eMMC 启动**：原厂 U-Boot → `emmc_autoscript` → `u-boot.emmc`（即 `u-boot-n1.bin`）→ `/extlinux/extlinux.conf`

## 作为 Flake 模块引入

在你自己的 NixOS 配置仓库中引入本仓库：

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixos-phicomm-n1.url = "github:27Aaron/nixos-phicomm-n1";
  };

  outputs = { nixpkgs, nixos-phicomm-n1, ... }: {
    nixosConfigurations.n1 = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        nixos-phicomm-n1.nixosModules.default
        {
          # 可选：填写 N1 底部贴纸的真实 Wi-Fi MAC
          hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";

          # 你的 fileSystems、网络、SSH 公钥与服务配置...
        }
      ];
    };
  };
}
```

### 模块选项（`hardware.phicommN1.*`）

| 选项 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `hardware.phicommN1.wifi.enable` | `bool` | `true` | 安装约 680 KB 的精简 BCM43455 Wi-Fi 固件包 |
| `hardware.phicommN1.wifi.macAddress` | `nullOr str` | `null` | 覆写 `brcmfmac43455-sdio.phicomm,n1.txt` 中的 `macaddr=`，避免多台设备使用相同默认 MAC |
| `hardware.phicommN1.bluetooth.enable` | `bool` | `true` | 启用蓝牙、打包 `BCM4345C0.hcd` 并注入 `uart_A` 蓝牙设备树 Overlay |
| `hardware.phicommN1.emmcOptimizations.enable` | `bool` | `true` | 面向 2GB RAM + 8GB eMMC 的默认优化（zram、关闭文档/channel/nixpkgs 源码树打包、自动 store 去重与每周 GC、限制 journald 日志上限 64M） |

针对 8GB eMMC 的核心瘦身设计：
- 通过 `hardware.deviceTree.filter = "*phicomm-n1*.dtb"` 只复制 41 KB 的 N1 设备树（`/boot` 仅占约 96 MB，而非 210+ MB）。
- 默认不拉取 ~600 MB 的 `linux-firmware` 与 ~400 MB 的 `nixpkgs` 源码树。

## 完整安装指南（写入内置 8GB eMMC）

以下流程已在 **Apple Silicon Mac + OrbStack（`aarch64-linux` NixOS VM）** 全程实测通过：因为同为 ARM64 架构，无需交叉编译或 QEMU 模拟，直接命中 `cache.nixos.org` 官方二进制缓存。任何原生 `aarch64-linux` NixOS 机器操作方式完全一致。

### 准备工作

- 斐讯 N1 一台，原厂固件 `<= V2.19`（若 `>= V2.22` 需先通过 fastboot 降级 `bootloader`/`boot`/`recovery`）。
- 闲置 U 盘一个（>= 4 GB，推荐 8~32 GB，会被清空）。
- 网线一根（建议初次安装时接入路由器方便 SSH）。
- 一台 `aarch64-linux` NixOS 构建环境（Apple Silicon Mac 可直接 `orb create nixos nixos`）。

### 阶段 1：借助 Armbian 初始化 eMMC 分区表与引导

原厂安卓 eMMC 没有标准 MBR 分区表。先借 `armbian-install` 一步到位建好 MBR、`BOOT_EMMC`（FAT32）分区、`emmc_autoscript` 和 `u-boot-n1.bin`：

1. 前往 [ophub/amlogic-s9xxx-armbian Releases](https://github.com/ophub/amlogic-s9xxx-armbian/releases) 下载最新 `amlogic_s905d` 服务器版镜像，解压后用 `dd`（`bs=4M`）写入 U 盘。
2. 将 U 盘插到 N1 **靠近 HDMI 的 USB 口**，通过 ADB 触发 U 盘启动：
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot update
   ```
3. 等待 1~2 分钟后 SSH 登录 Armbian（默认 `root` / `1234`），执行：
   ```bash
   armbian-install
   ```
   型号选 **`101`**（Phicomm-N1），文件系统选 **`1`**（ext4，阶段 4 装 NixOS 时会重格成 Btrfs）。
4. 执行 `poweroff`，拔掉 U 盘重新通电，确认 N1 可不插 U 盘直接进 Armbian。

### 阶段 2：构建 NixOS 启动 U 盘镜像

> **OrbStack 避坑提示**：部分 USB 2.0 U 盘在 OrbStack 的虚拟 xHCI 直通下会触发 SCSI I/O 超时重置。强烈建议直接在 OrbStack 里基于本地 SSD 制作 `.img` 镜像文件，再回到 macOS 原生 `dd` 写入 U 盘，速度更快且稳定。

在 `aarch64-linux` NixOS 虚拟机（如 `orb -m nixos`）中运行：

```bash
chmod +x ./scripts/build-usb-image.sh
./scripts/build-usb-image.sh \
  --armbian-img /path/to/Armbian_amlogic_s905d.img \
  --out /tmp/nixos-n1-usb.img \
  --ssh-key /path/to/your_id_ed25519.pub
```

在宿主机将 `/tmp/nixos-n1-usb.img`（约 2.3 GB）写入 U 盘：

```bash
# macOS 示例（将 diskX 替换为你的 U 盘编号）
diskutil unmountDisk /dev/diskX
sudo dd if=/tmp/nixos-n1-usb.img of=/dev/rdiskX bs=4M status=progress
sync
diskutil eject /dev/diskX
```

### 阶段 3：从 U 盘启动 NixOS

> **关键避坑（`usb 0` 冲突）**：`s905_autoscript` 默认只检查 `usb 0` 上的 `u-boot.ext`。首次 U 盘启动时，**请先拔掉另一个 USB 口的无线键鼠接收器等外设**，只留 NixOS U 盘插在靠近 HDMI 的接口，否则可能跳过 U 盘引导导致黑屏。

1. 插上网线和 NixOS 启动 U 盘，给 N1 通电。
2. 在路由器查看 `phicomm-n1` 的 IP，用你的 SSH 公钥免密登录：
   ```bash
   ssh root@<n1-ip>
   ```
3. 验证网卡（`end0`、`wlan0`）和内置 eMMC（主线 6.18 下为 `/dev/mmcblk1`）：
   ```bash
   uname -a
   ip -br a
   lsblk
   ```

### 阶段 4：将 NixOS（Btrfs `compress=zstd`）写入内置 8GB eMMC

从 U 盘进入 NixOS 后，内置 eMMC（`/dev/mmcblk1`）处于空闲状态，可以直接替换：

1. **在 N1 上整理 `/dev/mmcblk1p1`（`BOOT_EMMC`）并将 `/dev/mmcblk1p2` 格式化为 Btrfs**：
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

2. **在 `aarch64-linux` 构建机上构建 `emmc` 闭包并流式推入 N1**（N1 全程零编译）：
   ```bash
   EMMC_SYS=$(nix build .#nixosConfigurations.emmc.config.system.build.toplevel --no-link --print-out-paths)
   nix-store --export $(nix-store -qR "$EMMC_SYS") \
     | ssh root@<n1-ip> 'nix-store --store /mnt --import >/dev/null'
   ```

3. **在 N1 上注册系统 profile、写入 `extlinux.conf`、复制 SSH 公钥并卸载**：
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

4. **拔掉 U 盘**，断电重新通电，N1 即独立从内置 8GB eMMC 启动进入纯 NixOS。
5. 连接 Wi-Fi（可选）并验收蓝牙与磁盘空间：
   ```bash
   nmcli dev wifi connect "<SSID>" password "<密码>"
   bluetoothctl list
   df -h / /boot
   ```

## 日常远程更新

请勿在 N1 本机编译（2GB 内存易 OOM），始终在 `aarch64-linux` 构建机上构建并远程推送：

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```

## 开源协议

MIT
