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
  English · <a href="README.zh-CN.md">简体中文</a>
</p>

## Overview

A NixOS flake providing a hardware module, minimal BCM43455 wireless firmware, and an 8 GB eMMC install workflow for the **Phicomm N1 (Amlogic S905D)**.

- **Mainline kernel:** verified on Linux `6.18` (`nixos-unstable`), booting directly from internal eMMC with Btrfs `compress=zstd` (~730 MB used out of 6.5 GB).
- **Minimal wireless firmware:** ~680 KB BCM43455 Wi-Fi and Bluetooth bundle extracted from `raspberrypiWirelessFirmware`, with per-device MAC override and an inline `uart_A` Bluetooth Device Tree overlay.
- **8 GB eMMC footprint:** DTB filtering (`*phicomm-n1*.dtb`, ~96 MB `/boot` instead of >210 MB), zram swap, weekly Nix GC, 64 MB journald cap, and defaults that skip `linux-firmware` (~600 MB) and the bundled `nixpkgs` tree (~400 MB).
- **Chainloaded Distro Boot:** stock 2015 Amlogic U-Boot chains into mainline `u-boot-n1.bin` (`u-boot.ext` / `u-boot.emmc`), which boots NixOS-managed `/extlinux/extlinux.conf`.

## Hardware

| Component | Status | Notes |
|---|---|---|
| CPU / RAM | Verified | Amlogic S905D (`aarch64-linux`), 2 GB DDR3 + zram |
| Gigabit Ethernet | Verified | Mainline DTB `amlogic/meson-gxl-s905d-phicomm-n1.dtb` (`end0`, IPv4 + IPv6) |
| Internal eMMC (8 GB) | Verified | `/dev/mmcblk1` on Linux 6.18; ~730 MB used with Btrfs `compress=zstd` |
| USB 2.0 | Verified | USB boot, rootfs, and HID peripherals |
| HDMI Console | Verified | Native `tty0` console output |
| Wi-Fi (BCM43455) | Verified | ~680 KB firmware bundle (2.4 GHz & 5 GHz), optional per-device MAC override |
| Bluetooth (BCM43455) | Verified | Inline `uart_A` + `brcm,bcm43438-bt` DT overlay and `BCM4345C0.hcd` (`hci0`) |

## Usage

Add this repository as a flake input and import `nixosModules.default`:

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
          # Optional: set the real Wi-Fi MAC from the bottom sticker
          hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";

          # Your fileSystems, networking, SSH keys, and services...
        }
      ];
    };
  };
}
```

### Module Options

| Option | Type | Default | Description |
|---|---|---|---|
| `hardware.phicommN1.wifi.enable` | `bool` | `true` | Install the ~680 KB BCM43455 Wi-Fi firmware bundle and disable NetworkManager Wi-Fi powersave |
| `hardware.phicommN1.wifi.macAddress` | `nullOr str` | `null` | Override `macaddr=` in `brcmfmac43455-sdio.phicomm,n1.txt` to avoid duplicate default MACs |
| `hardware.phicommN1.bluetooth.enable` | `bool` | `true` | Enable BlueZ, bundle `BCM4345C0.hcd`, and apply the `uart_A` Bluetooth DT overlay |
| `hardware.phicommN1.emmcOptimizations.enable` | `bool` | `true` | Enable zram, periodic fstrim, volatile 32 MB journald, auto-optimise store, weekly GC (`7d`), and disable docs/channels/nixpkgs registry bundling |

## Layout

| Path | Contents |
|---|---|
| [`modules/phicomm-n1.nix`](modules/phicomm-n1.nix) | NixOS hardware module (`nixosModules.default`, `nixosModules.phicomm-n1`) |
| [`modules/usb-image.nix`](modules/usb-image.nix) | Declarative NixOS USB image module (`nixosModules.usb-image`) |
| [`pkgs/firmware.nix`](pkgs/firmware.nix) | Minimal BCM43455 Wi-Fi and Bluetooth firmware package (`packages.aarch64-linux.firmware`) |
| [`pkgs/uboot.nix`](pkgs/uboot.nix) | Pinned `u-boot-n1.bin` and compiled Amlogic autoscripts (`packages.aarch64-linux.uboot`) |
| [`pkgs/install-emmc.nix`](pkgs/install-emmc.nix) | Offline `n1-install-emmc` installer bundled into `usbImage` |
| [`hosts/`](hosts/) | Reference hosts: [`usb-image.nix`](hosts/usb-image.nix) (pure-Nix `usbImage`), [`emmc.nix`](hosts/emmc.nix) (Btrfs eMMC), and [`common.nix`](hosts/common.nix) |
| [`examples/`](examples/) | Standalone downstream flake template for building custom USB images and deploying to eMMC |
| [`docs/debug.md`](docs/debug.md) | Troubleshooting, firmware downgrade, UART serial debugging, and eMMC rescue guide |

## Installation and Updates

- [GitHub Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases): prebuilt bootable USB image (`nixos-phicomm-n1-usb.img.zst`, default login `root` / `phicomm-n1`).
- [INSTALL.md](INSTALL.md): boot chain and full 4-phase installation onto the internal 8 GB eMMC (including pure-Nix `nix build .#packages.aarch64-linux.usbImage`).
- [examples/README.md](examples/README.md): standalone downstream flake example you can copy and customize.
- [docs/debug.md](docs/debug.md): UART serial console, `>= V2.22` downgrade, USB boot black-screen checklist, Wi-Fi/BT checks, and eMMC recovery.

### `n1-install-emmc` TUI Preview

<table>
  <tr>
    <th width="50%" align="center">1. Partition</th>
    <th width="50%" align="center">2. SSH Keys</th>
  </tr>
  <tr>
    <td width="50%" align="center"><img src="docs/images/installer-partition.webp" width="100%" alt="Partition strategy" /></td>
    <td width="50%" align="center"><img src="docs/images/installer-ssh-keys.webp" width="100%" alt="SSH public key URL" /></td>
  </tr>
  <tr>
    <th width="50%" align="center">3. Password</th>
    <th width="50%" align="center">4. Confirm</th>
  </tr>
  <tr>
    <td width="50%" align="center"><img src="docs/images/installer-password.webp" width="100%" alt="Root password" /></td>
    <td width="50%" align="center"><img src="docs/images/installer-confirm.webp" width="100%" alt="Install confirmation" /></td>
  </tr>
</table>

Always build on an `aarch64-linux` host rather than on the N1 (2 GB RAM), then push over SSH:

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```

## References

- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian) & [ophub/u-boot](https://github.com/ophub/u-boot) (source of `u-boot-n1.bin` and Amlogic autoscripts)
