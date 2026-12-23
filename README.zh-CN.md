<h3 align="center">nixos-phicomm-n1</h3>

<p align="center">
  面向 <strong>斐讯 N1（Amlogic S905D）</strong> 的 NixOS Flake：主线 Linux 内核、BCM43455 无线固件与离线 USB 写入 eMMC 安装向导。
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/27Aaron/27Aaron/main/assets/dividers/laser.svg" width="520" alt="" />
</p>

<p align="center">
  <a href="https://nixos.org/"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/badge/NixOS-unstable-F29A94?style=for-the-badge&logo=nixos&logoColor=C2A2E8&labelColor=1B1B1D" /><source media="(prefers-color-scheme: light)" srcset="https://img.shields.io/badge/NixOS-unstable-CE514F?style=for-the-badge&logo=nixos&logoColor=7D5EA0&labelColor=F7F2EE" /><img alt="NixOS unstable" src="https://img.shields.io/badge/NixOS-unstable-F29A94?style=for-the-badge&logo=nixos&logoColor=C2A2E8&labelColor=1B1B1D" /></picture></a>
  <a href="modules/phicomm-n1.nix"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/badge/Amlogic-S905D-F29A94?style=for-the-badge&logo=arm&logoColor=C2A2E8&labelColor=1B1B1D" /><source media="(prefers-color-scheme: light)" srcset="https://img.shields.io/badge/Amlogic-S905D-CE514F?style=for-the-badge&logo=arm&logoColor=7D5EA0&labelColor=F7F2EE" /><img alt="Amlogic S905D (aarch64)" src="https://img.shields.io/badge/Amlogic-S905D-F29A94?style=for-the-badge&logo=arm&logoColor=C2A2E8&labelColor=1B1B1D" /></picture></a>
  <a href="pkgs/firmware.nix"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/badge/Wireless-BCM43455-F29A94?style=for-the-badge&logo=broadcom&logoColor=F2C478&labelColor=1B1B1D" /><source media="(prefers-color-scheme: light)" srcset="https://img.shields.io/badge/Wireless-BCM43455-CE514F?style=for-the-badge&logo=broadcom&logoColor=B8781C&labelColor=F7F2EE" /><img alt="Broadcom BCM43455 Wi-Fi and Bluetooth" src="https://img.shields.io/badge/Wireless-BCM43455-F29A94?style=for-the-badge&logo=broadcom&logoColor=F2C478&labelColor=1B1B1D" /></picture></a>
  <a href="LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/badge/License-MIT-F29A94?style=for-the-badge&logo=opensourceinitiative&logoColor=8BC799&labelColor=1B1B1D" /><source media="(prefers-color-scheme: light)" srcset="https://img.shields.io/badge/License-MIT-CE514F?style=for-the-badge&logo=opensourceinitiative&logoColor=3D8051&labelColor=F7F2EE" /><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-F29A94?style=for-the-badge&logo=opensourceinitiative&logoColor=8BC799&labelColor=1B1B1D" /></picture></a>
  <a href="https://github.com/27Aaron/nixos-phicomm-n1/actions/workflows/check.yml"><picture><source media="(prefers-color-scheme: dark)" srcset="https://img.shields.io/github/actions/workflow/status/27Aaron/nixos-phicomm-n1/check.yml?style=for-the-badge&logo=githubactions&logoColor=8BC799&label=CI&labelColor=1B1B1D&color=F29A94" /><source media="(prefers-color-scheme: light)" srcset="https://img.shields.io/github/actions/workflow/status/27Aaron/nixos-phicomm-n1/check.yml?style=for-the-badge&logo=githubactions&logoColor=3D8051&label=CI&labelColor=F7F2EE&color=CE514F" /><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/27Aaron/nixos-phicomm-n1/check.yml?style=for-the-badge&logo=githubactions&logoColor=8BC799&label=CI&labelColor=1B1B1D&color=F29A94" /></picture></a>
</p>

<p align="center">
  <a href="README.md">English</a> · 简体中文
  &nbsp;|&nbsp;
  <a href="INSTALL.zh-CN.md">安装指南</a> ·
  <a href="docs/debug.zh-CN.md">排障与救援</a> ·
  <a href="CHANGELOG.md">更新日志</a> ·
  <a href="https://github.com/27Aaron/nixos-phicomm-n1/releases">Releases</a>
</p>

<p align="center">
  <img src="docs/images/fastfetch.webp" width="680" alt="斐讯 N1 运行 NixOS 27.05 与 Linux 7.3.9" /><br />
  <sub>斐讯 N1 实机运行 NixOS 27.05（Linux 7.3.9），采用 tmpfs 根、512 MiB zram 与 Btrfs eMMC</sub>
</p>

## 核心特性

- **链式 Distro Boot：** 原厂 Amlogic U-Boot 加载 `u-boot-n1.bin`（`u-boot.ext` / `u-boot.emmc`）引导主线 NixOS `/extlinux/extlinux.conf`，已实机验证 Linux `6.18` / `7.3`，并在更新系统时自动原子同步 eMMC 引导文件。
- **为 2 GB 内存与 8 GB eMMC 深度减负：** 仅保留 `*phicomm-n1*.dtb`（`/boot` 约 98 MB），跳过 `linux-firmware`（~600 MB）与 `nixpkgs` 源码树（~400 MB）；完整 Btrfs `compress=zstd` 根分区仅占约 620 MB（U 盘镜像压缩后约 360 MB）。
- **离线 eMMC 全屏安装向导：** 基于 Go（`BubbleTea v2`）的单二进制 `n1-install-emmc` 支持离线写入 Btrfs / ext4、保留原厂 bootloader、迁移 `nmtui` Wi-Fi 配置并支持 HTTPS 拉取 SSH 公钥。
- **完整硬件适配：** 千兆有线与 Wi-Fi 按硬件序列号自动固定斐讯 OUI（`fc:7c:02`）持久化 MAC，内置约 680 KB BCM43455 无线固件与 60s 硬件看门狗，并提供按需开启的 `headless`、`media`、`usbOtg` 与 `led` 选项。

## 快速上手

### 1. 写入内置 eMMC

1. 从 [Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) 下载 `nixos-phicomm-n1-usb.img.zst`（或运行 `nix build .#packages.aarch64-linux.usbImage` 自行构建）并烧录至 U 盘。
2. 将 U 盘插在靠近 HDMI 的 USB 口通电启动，使用 `root` / `phicomm-n1` 登录并执行 `n1-install-emmc`。
3. 安装完成后关机、拔下 U 盘，重新通电即可从内置 8 GB eMMC 独立启动。

<p align="center">
  <img src="docs/images/installer.webp" width="680" alt="n1-install-emmc 全屏交互式 TUI 安装向导演示" /><br />
  <sub>离线 n1-install-emmc 全屏向导：可选 Btrfs / ext4、HTTPS 导入公钥、随时 Esc 回退与实时进度展示</sub>
</p>

> 详细烧录命令与 ADB 开启多引导见 [INSTALL.zh-CN.md](INSTALL.zh-CN.md)；`>= V2.22` 降级、UART 串口调试与 U 盘救援见 [docs/debug.zh-CN.md](docs/debug.zh-CN.md)。

### 2. 日常远程更新

请在 `aarch64-linux` 构建机（如 Apple Silicon Mac + OrbStack）上构建并经 SSH 推送，避免在 2 GB 内存的 N1 本机编译；若安装时选了 `ext4`，将 `.#emmc` 替换为 `.#emmc-ext4`：

```bash
nixos-rebuild switch --flake .#emmc --target-host root@<n1-ip>
```

## 自定义配置

### 从模板初始化

一行命令生成独立的下游 Flake 仓库（同时包含 eMMC 远程部署与自定义 USB 镜像构建目标）：

```bash
nix flake new -t github:27Aaron/nixos-phicomm-n1 my-phicomm-n1
```

### 引入 NixOS 模块

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixos-phicomm-n1 = {
      url = "github:27Aaron/nixos-phicomm-n1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, nixos-phicomm-n1, ... }: {
    nixosConfigurations.n1 = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        nixos-phicomm-n1.nixosModules.default
        {
          # 可选：填写机身底部贴纸的真实 MAC 地址
          # hardware.phicommN1.ethernet.macAddress = "fc:7c:02:xx:xx:xx";
          # hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";
          # hardware.phicommN1.headless.enable = true;
        }
      ];
    };
  };
}
```

### 模块选项（`hardware.phicommN1.*`）

| 选项 | 默认值 | 说明 |
|---|---|---|
| `ethernet.macAddress` | `null` | 通过 `systemd.network.links` 固定 `end0` MAC；未设置时按硬件序列号（`/proc/device-tree/serial-number`）自动派生斐讯 OUI（`fc:7c:02`）持久化 MAC |
| `wifi.enable` | `true` | 安装 BCM43455 固件、关闭省电、忽略 NetworkManager 的 `wifi-p2p`，并在未设 MAC 时通过 udev 派生配对的斐讯 OUI（`fc:7c:02`）持久化 MAC |
| `wifi.macAddress` | `null` | 覆写 NVRAM（`brcmfmac43455-sdio.phicomm,n1.txt`）中的 `macaddr=` 并切换为 `permanent` |
| `wifi.sdioIrq` | `false` | 为 `sd_emmc_a` 注入 `cap-sdio-irq` Overlay，降低空闲 SDIO 轮询中断并提升 Wi-Fi 吞吐 |
| `bluetooth.enable` | `false` | 启用 BlueZ、打包 `BCM4345C0.hcd` 并注入 `uart_A` 蓝牙设备树 Overlay（`hci0`） |
| `led.trigger` | `null` | 前置白灯触发模式（设为 `"none"` 熄灯，或 `"heartbeat"`、`"mmc1"` 等） |
| `headless.enable` | `false` | 屏蔽 HDMI、GPU、VDEC、音频与红外模块，移除 `console=tty0` 并将 CMA 缩至 `16 MiB` |
| `media.enable` | `false` | 开启 Mesa Lima（`vddgpu` Overlay）与 S905D `meson/vdec/gxl_*.bin` 硬解固件（与 `headless` 互斥） |
| `usbOtg.enable` | `false` | 将 `&usb` 切为 `dr_mode = "peripheral"` 以启用 USB Gadget 从设备模式（该口将不再作为 Host） |
| `uboot.syncEmmc` | `true` | 在 FAT32 eMMC `/boot` 上原子同步 `emmc_autoscript` 与 `u-boot.emmc`（文件未变时零写入） |
| `emmcOptimizations.enable` | `true` | 应用面向 2 GB 内存与 8 GB eMMC 的内存、存储、日志与闭包精简配置（详见下方折叠说明） |

<details>
<summary>展开查看 <code>emmcOptimizations.enable</code> 具体包含的优化项</summary>

- **内存与稳定性：** `cma=64M`（`headless` 下为 `16M`）、`100%` zram `zstd`（`swappiness=180`、`page-cluster=0`、`zswap.enabled=0`）、在 `system` 与 `user` 切片启用 `systemd-oomd` 并保护 `sshd`。
- **存储与寿命：** 每周 `fstrim`、月度零 Python Btrfs scrub、重启自动清理 `/tmp`、持久化 `journald` 限制 `32M`（`5m` 刷盘）、`coredump` 限制 `64M`。
- **闭包与 Nix GC：** 默认关闭 `documentation`、`fonts.fontconfig`、桌面 XDG 缓存、`ModemManager`、本机重编译工具、channel 与 `nixpkgs` 源码树；设置 `min-free`（`256M`）/ `max-free`（`1G`）及兼容 `nh.clean` 的每周 GC（`7d`）。

</details>

## 硬件支持

| 模块 | 已验证状态与说明 |
|---|---|
| CPU / 内存 / 看门狗 | Amlogic S905D（`aarch64-linux`），2 GB DDR3、`schedutil` 调频、温控、`c8834000.rng`、60s `meson_gxbb_wdt` |
| eMMC（8 GB） | `/dev/mmcblk1`，512 MiB FAT32 `/boot` + Btrfs `compress=zstd`（默认）或 `ext4`，`initrd` 预加载 `mmc_block` |
| 千兆有线网卡 | RTL8211F（`end0`），IPv4 + IPv6，自动持久化单机 MAC 或支持底部贴纸覆写 |
| Wi-Fi / 蓝牙 | BCM43455 2.4/5 GHz（实测 433 Mbps，预加载 `reset_gpio`/`pwm_meson`，黑名单 `btsdio`）；按需开启 UART 蓝牙（`hci0`） |
| 显示 / 媒体 / 指示灯 | HDMI `tty0` + 音频 + 红外 + CEC；按需支持 `headless`、`media`（Lima + VDEC）与 `n1:white:status` 灯光触发 |
| USB 2.0 | U 盘引导、根分区、HID 外设；按需支持 `usbOtg` 从设备模式 |

## 仓库结构

| 路径 | 内容 |
|---|---|
| [`modules/`](modules/) | 硬件模块（`nixosModules.default`）与 USB 镜像模块（`nixosModules.usb-image`） |
| [`pkgs/`](pkgs/) | `firmware`（BCM43455）、`uboot`（`u-boot-n1.bin` + 引导脚本）、`install-emmc` Go TUI |
| [`hosts/`](hosts/) | 参考主机配置（`usb-image`、`emmc`、`emmc-ext4`、`common`） |
| [`examples/`](examples/) | 独立下游 Flake 模板（同时导出为 `templates.default`） |
| [`docs/`](docs/) | 排障、`>= V2.22` 降级、UART 串口与截图资源 |

## 参考

- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian) & [ophub/u-boot](https://github.com/ophub/u-boot)（`u-boot-n1.bin` 与 Amlogic 多引导脚本）
