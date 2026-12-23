<h3 align="center">nixos-phicomm-n1</h3>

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
</p>

<p align="center">
  <img src="docs/images/fastfetch.webp" width="680" alt="斐讯 N1 运行 NixOS 27.05 与 Linux 7.3.9" /><br />
  <sub>斐讯 N1 实机运行 NixOS 27.05（Linux 7.3.9）· tmpfs 根 · 512 MiB zram · Btrfs eMMC</sub>
</p>

## 概述

面向 **斐讯 N1（Amlogic S905D）** 的 NixOS Flake，提供主线内核支持、BCM43455 无线固件及声明式 USB / eMMC 安装流程。

- **链式 Distro Boot：** 原厂 Amlogic U-Boot 加载 `u-boot-n1.bin`（`u-boot.ext` / `u-boot.emmc`）引导 NixOS `/extlinux/extlinux.conf`，已实机验证 Linux `6.18` / `7.3`。
- **适配 8 GB eMMC：** 仅保留 `*phicomm-n1*.dtb`（`/boot` 约 98 MB），跳过 `linux-firmware`（~600 MB）与 `nixpkgs` 源码树（~400 MB）；默认 `emmc` 镜像在 Btrfs `compress=zstd` 下约占 730 MB。
- **开箱无线支持：** 从 `raspberrypiWirelessFirmware` 提取约 680 KB BCM43455 Wi-Fi/蓝牙固件，并内联 `uart_A` 蓝牙设备树 Overlay。

## 硬件支持

| 硬件 | 已验证规格 |
|---|---|
| CPU / 内存 | Amlogic S905D（`aarch64-linux`），2 GB DDR3 + zram 调优 + 60s 硬件看门狗 |
| 有线网卡 | `amlogic/meson-gxl-s905d-phicomm-n1.dtb`（`end0`，IPv4 + IPv6） |
| eMMC（8 GB） | `/dev/mmcblk1`，512 MiB FAT32 `/boot` + Btrfs `compress=zstd`（默认）或 `ext4` |
| USB 2.0 / HDMI | U 盘引导、根分区、HID 外设、原生 `tty0` 控制台 |
| Wi-Fi / 蓝牙 | BCM43455 Wi-Fi（2.4/5 GHz，支持覆写 MAC）；蓝牙按需开启（`uart_A` Overlay，`hci0`） |

## 使用方式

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
          # 可选：填写机身底部贴纸的真实 Wi-Fi MAC
          hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";
        }
      ];
    };
  };
}
```

| 选项 | 默认值 | 作用 |
|---|---|---|
| `hardware.phicommN1.wifi.enable` | `true` | 安装 BCM43455 Wi-Fi 固件、关闭 Wi-Fi 省电，并在未设 `wifi.macAddress` 时由 NetworkManager 派生单机唯一的 `stable` MAC |
| `hardware.phicommN1.wifi.macAddress` | `null` | 覆写 NVRAM（`brcmfmac43455-sdio.phicomm,n1.txt`）中的 `macaddr=` 并切换为 `permanent` MAC |
| `hardware.phicommN1.wifi.sdioIrq` | `false` | 按需启用：为 `sd_emmc_a` 注入 `cap-sdio-irq` Overlay，降低空闲 SDIO 轮询中断并提升 Wi-Fi 吞吐 |
| `hardware.phicommN1.bluetooth.enable` | `false` | 按需启用 BlueZ、打包 `BCM4345C0.hcd` 并注入 `uart_A` Overlay |
| `hardware.phicommN1.led.trigger` | `null` | 前置白灯触发模式（设为 `"none"` 可彻底熄灯，或 `"heartbeat"`、`"mmc1"` 等） |
| `hardware.phicommN1.headless.enable` | `false` | 按需启用：屏蔽 HDMI/GPU/VDEC/音频/红外模块、移除 `console=tty0` 并将 CMA 缩至 `16 MiB` |
| `hardware.phicommN1.emmcOptimizations.enable` | `true` | `cma=64M`、`100%` zram（`swappiness=180`、`page-cluster=0`）、`systemd-oomd`（`system` + `user` 切片并保护 `sshd`）、定期 `fstrim`、Btrfs 月度自动 scrub、32 MB 持久化 journald（`5m` 刷盘）、64 MB coredump 上限、重启清 `/tmp`、Nix `min-free`/`max-free`、每周自动 store 去重与兼容 `nh.clean` 的 GC（`7d`），关闭文档/channel/`nixpkgs` 打包 |

## 安装与更新

1. 从 [Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) 下载 `nixos-phicomm-n1-usb.img.zst`（或 `nix build .#packages.aarch64-linux.usbImage`）写入 U 盘。
2. 从 U 盘启动（`root` / `phicomm-n1`），运行 `n1-install-emmc` 离线写入内置 eMMC（默认 Btrfs `compress=zstd`，可选 `ext4`）并保留原厂 bootloader。

完整步骤见 [INSTALL.zh-CN.md](INSTALL.zh-CN.md)，下游模板见 [examples/](examples/)，`>= V2.22` 降级、UART 串口与救援见 [docs/debug.zh-CN.md](docs/debug.zh-CN.md)。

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

在 `aarch64-linux` 构建机上构建更新（避免在 2 GB 内存的 N1 本机编译），经 SSH 推送（如安装时选了 `ext4`，请改为 `.#emmc-ext4`）：

```bash
nixos-rebuild switch --flake .#emmc --target-host root@<n1-ip> --build-host localhost
```

## 仓库结构

| 路径 | 内容 |
|---|---|
| [`modules/`](modules/) | 硬件模块（`nixosModules.default`）与 USB 镜像模块（`nixosModules.usb-image`） |
| [`pkgs/`](pkgs/) | `firmware`（BCM43455）、`uboot`（`u-boot-n1.bin` + 引导脚本）、`install-emmc` TUI |
| [`hosts/`](hosts/) | 参考主机配置（`usb-image`、`emmc`、`emmc-ext4`、`common`） |
| [`examples/`](examples/) | 独立下游 Flake 模板 |
| [`docs/`](docs/) | 排障、固件降级、UART 串口与截图资源 |

## 参考

- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian) & [ophub/u-boot](https://github.com/ophub/u-boot)（`u-boot-n1.bin` 与 Amlogic 引导脚本）
