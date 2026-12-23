# 安装指南

[English](INSTALL.md) · 简体中文 · [返回 README](README.zh-CN.md)

本指南将 NixOS（默认 Btrfs `compress=zstd`，可选 `ext4`）写入斐讯 N1 内置 8 GB eMMC。启动 U 盘镜像已预置离线 `emmc` / `emmc-ext4` 系统闭包与一键安装工具 `n1-install-emmc`——**无需额外下载 Armbian，也无需在 N1 本机编译**。

## 引导链原理

斐讯 N1 出厂内置 2015 年的 Amlogic Android U-Boot，不支持 UEFI，也无法直接解析 `extlinux.conf`。本方案从 FAT32 引导分区链式加载主线二段 U-Boot（`u-boot-n1.bin`，U-Boot 2021.07，支持 Distro Boot）：

- **U 盘启动：** 原厂 U-Boot → `s905_autoscript` → `u-boot.ext`（即 `u-boot-n1.bin`）→ ext4 根分区的 `/boot/extlinux/extlinux.conf`（或 FAT32 `/extlinux/extlinux.conf`）
- **eMMC 启动：** 原厂 U-Boot → `emmc_autoscript` → `u-boot.emmc`（即 `u-boot-n1.bin`）→ `BOOT_EMMC` 上的 `/extlinux/extlinux.conf`

## 准备工作

- 斐讯 N1 一台，原厂固件 `<= V2.19`（若 `>= V2.22`，请先按 [docs/debug.zh-CN.md](docs/debug.zh-CN.md) 降级 `bootloader`、`boot` 与 `recovery`）。
- 闲置 U 盘一个（`>= 4 GB`，推荐 8–32 GB，会被清空）。
- 网线或 HDMI 显示器 + 键盘（用于首次登录）。
- *（可选，用于自定义构建与日常远程更新）* 一台 `aarch64-linux` NixOS 构建机（如 Apple Silicon Mac + OrbStack：`orb create nixos nixos`）。

## 阶段 1：获取或构建 NixOS 启动 U 盘镜像

> [!TIP]
> **OrbStack 避坑：** 部分 USB 2.0 U 盘在 OrbStack 虚拟 xHCI 直通下会触发 SCSI I/O 超时重置。建议在本地 SSD 上下载或构建 `.img.zst` 镜像，再回到 macOS 用原生 `dd` 写入 U 盘。

直接从 [GitHub Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) 下载 `nixos-phicomm-n1-usb.img.zst`（默认账号密码：`root` / `phicomm-n1`），或在 `aarch64-linux` NixOS 主机自行构建：

```bash
nix build .#packages.aarch64-linux.usbImage
```

在宿主机解压并写入镜像（压缩后约 490 MB）到 U 盘：

```bash
# macOS 示例（将 diskX 替换为你的外部磁盘编号）
diskutil unmountDisk /dev/diskX
zstd -d -f nixos-phicomm-n1-usb.img.zst -o /tmp/nixos-phicomm-n1-usb.img
sudo dd if=/tmp/nixos-phicomm-n1-usb.img of=/dev/rdiskX bs=4M status=progress
sync
diskutil eject /dev/diskX
rm -f /tmp/nixos-phicomm-n1-usb.img
```

> [!WARNING]
> 预构建的 USB 镜像默认登录为 `root` / `phicomm-n1`（支持本地控制台与 SSH 登录）。接入不可信网络前请立即修改密码，或在写入 eMMC 时配置 SSH 公钥登录。

## 阶段 2：从 U 盘启动 NixOS

> [!IMPORTANT]
> **`usb 0` 冲突提示：** 首次 U 盘启动时，请将 NixOS U 盘插在靠近 HDMI 的 USB 口，若遇到黑屏请先拔掉另一个 USB 口的无线键鼠接收器等外设。

1. 将 NixOS U 盘插到 N1 **靠近 HDMI 的 USB 口**。
2. 如果 N1 当前是原厂安卓 `<= V2.19`，通过 ADB 触发 U 盘启动（首次会自动执行 `aml_autoscript` 保存多引导环境变量并自动重启一次）：
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot update
   ```
   *（若此前已开启过多引导，直接插上 U 盘断电重通电即可。）*
3. 等待首次启动初始化完成，通过 SSH（`ssh root@<n1-ip>`）或 HDMI 控制台使用 `root` / `phicomm-n1` 登录。

   > [!NOTE]
   > **首次 U 盘启动等待提示：** 第一次开机时，NixOS 会自动执行 `Grow the root partition and filesystem to fill the SD card`（`resize2fs`）将 ext4 根分区扩容至整个 U 盘容量。大容量或低速 USB 2.0 U 盘在此步骤停留 **1～3 分钟以上**属正常现象，**切勿断电**，完成后即可登录，后续重启都会很快。
4. *（可选，纯 Wi-Fi 使用时）* 先用 `nmtui` 或 `nmcli` 连上 Wi-Fi——`n1-install-emmc` 会把保存的 Wi-Fi 配置自动迁移到 eMMC：
   ```bash
   nmtui
   # 或：nmcli dev wifi connect "<SSID>" password "<密码>"
   ```

## 阶段 3：写入内置 8 GB eMMC

### 方式 A：一键离线安装（推荐）

直接在 N1 上运行内置的全屏 TUI 安装向导，可交互选择跳过或从 HTTPS 链接拉取 SSH 公钥，并设置本地 root 密码：

```bash
# 启动全屏 TUI 向导（在步骤 1 中可选 Btrfs 或 ext4）
n1-install-emmc

# 或直接传入参数（例如 ext4 根分区 + HTTPS 公钥链接）
n1-install-emmc --fs ext4 --ssh-key-url https://github.com/<你的GitHub用户名>.keys
```

`n1-install-emmc` 会自动完成全部安全步骤：
1. 自动识别内置 eMMC（`sysfs` 类型为 `MMC` 的 `mmcblk*`），并检查防呆（若当前已从 eMMC 启动会直接拒绝执行）。
2. 引导选择分区策略与根文件系统（默认 Btrfs `compress=zstd`，可选 `ext4`）、可选从 HTTPS 链接拉取并校验 SSH 公钥、以及设置本地 root 密码。
3. 备份 eMMC 开头 4 MiB 原厂 bootloader，写入斐讯 N1 安全偏移 MBR 分区表（`68..580 MiB` FAT32 `BOOT_EMMC`，`800 MiB..100%` Btrfs/ext4 `NIXOS_ROOT`），再将原厂 bootloader 精确还原回字节 `0..444` 与扇区 `1..8191`（不破坏新 MBR 分区表）。*（若 eMMC 已用 `armbian-install` 分过区，可加 `--keep-partitions` 保留现有分区表。）*
4. 将 `emmc_autoscript`、`u-boot-n1.bin` 和 `u-boot.emmc` 写入 `BOOT_EMMC`。
5. 离线安装对应的预置 NixOS 闭包（Btrfs `compress=zstd` 在 6.5 GB 根分区仅占约 730 MB；`ext4` 约占 1.1–1.3 GB）。
6. 写入 `/root/.ssh/authorized_keys`、迁移已保存的 `nmtui` Wi-Fi 配置，并应用设置的本地 root 密码。

<table>
  <tr>
    <th width="50%" align="center">1. 分区策略</th>
    <th width="50%" align="center">2. SSH 公钥</th>
  </tr>
  <tr>
    <td width="50%" align="center"><img src="docs/images/installer-partition.webp" width="100%" alt="分区策略" /></td>
    <td width="50%" align="center"><img src="docs/images/installer-ssh-keys.webp" width="100%" alt="拉取 SSH 公钥" /></td>
  </tr>
  <tr>
    <th width="50%" align="center">3. 本地密码</th>
    <th width="50%" align="center">4. 写入确认</th>
  </tr>
  <tr>
    <td width="50%" align="center"><img src="docs/images/installer-password.webp" width="100%" alt="设置 root 密码" /></td>
    <td width="50%" align="center"><img src="docs/images/installer-confirm.webp" width="100%" alt="安装确认" /></td>
  </tr>
</table>

安装完成后关机：

```bash
poweroff
```

**拔掉 U 盘**，断电再重新通电，N1 即可独立从内置 8 GB eMMC 启动进入纯 NixOS。

### 方式 B：安装你自己定制的 Flake 闭包

如果你在 `aarch64-linux` 构建机上按 [`examples/`](examples/) 定制了自己的 `n1-emmc` 配置：

```bash
# 在 aarch64-linux 构建机上构建并推入 N1：
EMMC_SYS=$(nix build .#nixosConfigurations.n1-emmc.config.system.build.toplevel --no-link --print-out-paths)
echo "$EMMC_SYS"
nix-store --export $(nix-store -qR "$EMMC_SYS") \
  | ssh root@<n1-ip> 'nix-store --import >/dev/null'

# 然后在 N1 上执行：
n1-install-emmc --system "<上一步输出的 store 路径>"
poweroff
```

## 验收与日常远程更新

拔掉 U 盘从 eMMC 独立开机后验证：

```bash
uname -a
df -h / /boot
ip -br a
# 若开启了 hardware.phicommN1.bluetooth.enable = true：
bluetoothctl show
```

后续日常更新请始终在 `aarch64-linux` 构建机上构建并经 SSH 推送（勿在 2 GB 内存的 N1 本机编译；若安装时选择了 `ext4`，请将 `.#emmc` 替换为 `.#emmc-ext4`）：

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```

遇到 `>= V2.22` 降级、黑屏排错、UART 串口调试或 U 盘救援需求，请参阅 [docs/debug.zh-CN.md](docs/debug.zh-CN.md)。
