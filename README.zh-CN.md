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

## 概述

面向 **斐讯 N1（Amlogic S905D）** 的 NixOS Flake，提供硬件支持模块、精简 BCM43455 无线固件与内置 8 GB eMMC 安装流程。

- **主线内核：** 已在 Linux `6.18`（`nixos-unstable`）实机验证，从内置 8 GB eMMC 独立启动，Btrfs `compress=zstd` 根分区约占 730 MB / 6.5 GB。
- **精简无线固件：** 从 `raspberrypiWirelessFirmware` 提取约 680 KB 的 BCM43455 Wi-Fi 与蓝牙固件，支持按机覆写 MAC，并内联 `uart_A` 蓝牙设备树 Overlay。
- **8 GB eMMC 瘦身：** 通过 `hardware.deviceTree.filter = "*phicomm-n1*.dtb"` 将 `/boot` 压至约 96 MB（原 >210 MB）；默认启用 zram、每周 Nix GC、64 MB journald 上限，且不拉取 `linux-firmware`（~600 MB）与 `nixpkgs` 源码树（~400 MB）。
- **链式 Distro Boot：** 原厂 2015 Android U-Boot 链式加载主线 `u-boot-n1.bin`（`u-boot.ext` / `u-boot.emmc`），再解析 NixOS 维护的 `/extlinux/extlinux.conf`。

## 硬件支持

| 硬件 | 状态 | 说明 |
|---|---|---|
| CPU / 内存 | 已验证 | Amlogic S905D（`aarch64-linux`），2 GB DDR3 + zram |
| 千兆有线网卡 | 已验证 | 主线设备树 `amlogic/meson-gxl-s905d-phicomm-n1.dtb`（`end0`，IPv4 + IPv6） |
| 内置 8 GB eMMC | 已验证 | Linux 6.18 下为 `/dev/mmcblk1`；Btrfs `compress=zstd` 约占 730 MB |
| USB 2.0 | 已验证 | U 盘引导、根分区与 HID 外设 |
| HDMI 控制台 | 已验证 | 原生 `tty0` 控制台输出 |
| Wi-Fi（BCM43455） | 已验证 | 约 680 KB 精简固件（2.4 GHz & 5 GHz），支持按机自定义真实 MAC |
| 蓝牙（BCM43455） | 已验证 | 内联 `uart_A` + `brcm,bcm43438-bt` 设备树 Overlay 与 `BCM4345C0.hcd`（`hci0`） |

## 使用方式

将本仓库作为 Flake input 引入，并加载 `nixosModules.default`：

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

### 模块选项

| 选项 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `hardware.phicommN1.wifi.enable` | `bool` | `true` | 安装约 680 KB 的精简 BCM43455 Wi-Fi 固件包，并默认关闭 NetworkManager Wi-Fi 省电防延迟抖动 |
| `hardware.phicommN1.wifi.macAddress` | `nullOr str` | `null` | 覆写 `brcmfmac43455-sdio.phicomm,n1.txt` 中的 `macaddr=`，避免多台设备使用相同默认 MAC |
| `hardware.phicommN1.bluetooth.enable` | `bool` | `true` | 启用 BlueZ、打包 `BCM4345C0.hcd` 并注入 `uart_A` 蓝牙设备树 Overlay |
| `hardware.phicommN1.emmcOptimizations.enable` | `bool` | `true` | 启用 zram、定期 fstrim 与内存 32 MB volatile journald，关闭文档、channel 与 nixpkgs 源码树打包，开启自动 store 去重与每周 GC（`7d`） |

## 仓库结构

| 路径 | 内容 |
|---|---|
| [`modules/phicomm-n1.nix`](modules/phicomm-n1.nix) | NixOS 硬件模块（`nixosModules.default`、`nixosModules.phicomm-n1`） |
| [`modules/usb-image.nix`](modules/usb-image.nix) | 声明式 NixOS USB 镜像模块（`nixosModules.usb-image`） |
| [`pkgs/firmware.nix`](pkgs/firmware.nix) | 精简 BCM43455 Wi-Fi 与蓝牙固件包（`packages.aarch64-linux.firmware`） |
| [`pkgs/uboot.nix`](pkgs/uboot.nix) | 固定版本的 `u-boot-n1.bin` 与现场编译的 Amlogic 引导脚本（`packages.aarch64-linux.uboot`） |
| [`pkgs/install-emmc.nix`](pkgs/install-emmc.nix) | 预装进 `usbImage` 的离线一键刷写内置 eMMC 工具 `n1-install-emmc` |
| [`hosts/`](hosts/) | 参考主机配置：[`usb-image.nix`](hosts/usb-image.nix)（纯 Nix `usbImage`）、[`emmc.nix`](hosts/emmc.nix)（Btrfs eMMC）与 [`common.nix`](hosts/common.nix) |
| [`examples/`](examples/) | 可直接复制使用的下游 Flake 示例模板（支持一键构建 USB 镜像与部署 eMMC） |
| [`docs/debug.zh-CN.md`](docs/debug.zh-CN.md) | 排障、固件降级、UART 串口调试与 eMMC 救援手册 |

## 安装与更新

- [GitHub Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases)：预构建的可启动 USB 镜像（`nixos-phicomm-n1-usb.img.zst`，默认账号密码 `root` / `phicomm-n1`）。
- [INSTALL.zh-CN.md](INSTALL.zh-CN.md)：引导链原理与写入内置 8 GB eMMC 的四阶段完整流程（支持纯 Nix `nix build .#packages.aarch64-linux.usbImage`）。
- [examples/README.md](examples/README.md)：下游独立 Flake 示例，复制后改公钥即可使用。
- [docs/debug.zh-CN.md](docs/debug.zh-CN.md)：UART 串口调试、`>= V2.22` 降级、U 盘启动黑屏排查、Wi-Fi/蓝牙检查与 eMMC 救援。

### `n1-install-emmc` TUI 预览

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

请勿在 N1 本机编译（2 GB 内存易 OOM），始终在 `aarch64-linux` 构建机上构建并经 SSH 推送：

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```

## 参考

- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian) & [ophub/u-boot](https://github.com/ophub/u-boot)（提供 `u-boot-n1.bin` 与 Amlogic 引导脚本）
