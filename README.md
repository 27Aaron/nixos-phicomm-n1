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

<p align="center">
  <img src="docs/images/fastfetch.webp" width="680" alt="NixOS 27.05 running Linux 7.3.9 on Phicomm N1" /><br />
  <sub>NixOS 27.05 (Linux 7.3.9) on Phicomm N1 · tmpfs root · 512 MiB zram · Btrfs eMMC</sub>
</p>

## Overview

NixOS flake for the **Phicomm N1 (Amlogic S905D)** with mainline kernel support, BCM43455 wireless firmware, and a declarative USB-to-eMMC installer.

- **Chainloaded Distro Boot:** stock Amlogic U-Boot loads `u-boot-n1.bin` (`u-boot.ext` / `u-boot.emmc`) to boot NixOS `/extlinux/extlinux.conf` on Linux `6.18` / `7.3`.
- **8 GB eMMC footprint:** filters DTBs to `*phicomm-n1*.dtb` (~98 MB `/boot`), skips `linux-firmware` (~600 MB) and bundled `nixpkgs` (~400 MB); minimal `emmc` image uses ~620 MB on Btrfs `compress=zstd` (~360 MB USB `.img.zst`).
- **Wireless out of the box:** ~680 KB BCM43455 Wi-Fi/Bluetooth firmware from `raspberrypiWirelessFirmware` plus an inline `uart_A` Bluetooth DT overlay.

## Hardware

| Component | Verified Notes |
|---|---|
| CPU / RAM | Amlogic S905D (`aarch64-linux`), 2 GB DDR3 + tuned zram + 60s hardware watchdog |
| Ethernet | `amlogic/meson-gxl-s905d-phicomm-n1.dtb` (`end0`, IPv4 + IPv6) |
| eMMC (8 GB) | `/dev/mmcblk1`, 512 MiB FAT32 `/boot` + Btrfs `compress=zstd` (default) or `ext4` |
| USB 2.0 / HDMI | USB boot, rootfs, HID peripherals, native `tty0` console |
| Wi-Fi / Bluetooth | BCM43455 Wi-Fi (2.4/5 GHz, optional MAC override); opt-in Bluetooth (`uart_A` DT overlay, `hci0`) |

## Usage

Scaffold a ready-to-edit downstream flake directly from the template:

```bash
nix flake new -t github:27Aaron/nixos-phicomm-n1 my-phicomm-n1
```

Or import `nixosModules.default` in your own `flake.nix`:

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
          # Optional: set the Wi-Fi MAC printed on the bottom sticker
          hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";
        }
      ];
    };
  };
}
```

| Option | Default | Effect |
|---|---|---|
| `hardware.phicommN1.ethernet.macAddress` | `null` | Overrides `end0` MAC via `systemd.network.links`; when unset, replaces U-Boot's random MAC with a persistent per-device MAC derived from `/proc/device-tree/serial-number` (or `/etc/machine-id`) |
| `hardware.phicommN1.wifi.enable` | `true` | Installs BCM43455 Wi-Fi firmware, disables Wi-Fi powersave, ignores unsupported `wifi-p2p` in NetworkManager, and derives a per-device `stable` MAC under NetworkManager when `wifi.macAddress` is unset |
| `hardware.phicommN1.wifi.macAddress` | `null` | Overrides `macaddr=` in NVRAM (`brcmfmac43455-sdio.phicomm,n1.txt`) and sets NetworkManager to `permanent` |
| `hardware.phicommN1.wifi.sdioIrq` | `false` | Opt-in: applies `cap-sdio-irq` DT overlay on `sd_emmc_a` to reduce idle MMC polling IRQs and boost Wi-Fi throughput |
| `hardware.phicommN1.bluetooth.enable` | `false` | Opt-in: enables BlueZ, bundles `BCM4345C0.hcd`, applies `uart_A` overlay |
| `hardware.phicommN1.led.trigger` | `null` | Optional trigger for front white LED (`"none"` to turn off, `"heartbeat"`, `"mmc1"`, etc.) |
| `hardware.phicommN1.headless.enable` | `false` | Opt-in: blacklists HDMI/GPU/VDEC/audio/IR modules, drops `console=tty0`, and shrinks CMA to `16 MiB` |
| `hardware.phicommN1.media.enable` | `false` | Opt-in: enables Mesa Lima Mali-450 GPU acceleration (`vddgpu` DT overlay) and S905D `meson/vdec/gxl_*.bin` decode firmware (mutually exclusive with `headless`) |
| `hardware.phicommN1.usbOtg.enable` | `false` | Opt-in: switches `&usb` to `dr_mode = "peripheral"` for USB OTG gadget mode (disables host mode on the OTG port) |
| `hardware.phicommN1.uboot.syncEmmc` | `true` | Atomically keeps `/boot/emmc_autoscript` and `/boot/u-boot.emmc` synchronized on FAT32 eMMC `/boot` (no-op when unchanged) |
| `hardware.phicommN1.emmcOptimizations.enable` | `true` | `cma=64M`, `100%` zram (`swappiness=180`, `page-cluster=0`), `systemd-oomd` (`system` + `user` slices, `sshd` protected), `fstrim`, monthly Btrfs scrub, 32 MB persistent journald (`5m` sync), 64 MB coredump cap, `/tmp` clean on boot, Nix `min-free`/`max-free` & `nh`-compatible GC (`7d`), no docs/fontconfig/channels/bundled `nixpkgs` |

## Installation

1. Flash `nixos-phicomm-n1-usb.img.zst` from [Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) (or `nix build .#packages.aarch64-linux.usbImage`) to a USB drive.
2. Boot from USB (`root` / `phicomm-n1`) and run `n1-install-emmc` to install offline onto internal eMMC (Btrfs `compress=zstd` by default, or optional `ext4`) while preserving the onboard bootloader.

See [INSTALL.md](INSTALL.md) for full steps, [examples/](examples/) for a downstream flake template, and [docs/debug.md](docs/debug.md) for `>= V2.22` downgrade, UART serial debugging, and recovery.

<p align="center">
  <img src="docs/images/installer.webp" width="680" alt="n1-install-emmc interactive TUI installer walkthrough" /><br />
  <sub>n1-install-emmc interactive TUI · Btrfs / ext4 · HTTPS SSH keys · step-back navigation &amp; live progress</sub>
</p>

Build updates on an `aarch64-linux` host (avoid building on the 2 GB N1) and push over SSH (use `.#emmc-ext4` if you installed with `ext4`):

```bash
nixos-rebuild switch --flake .#emmc --target-host root@<n1-ip>
```

## Layout

| Path | Contents |
|---|---|
| [`modules/`](modules/) | Hardware (`nixosModules.default`) and USB image (`nixosModules.usb-image`) modules |
| [`pkgs/`](pkgs/) | `firmware` (BCM43455), `uboot` (`u-boot-n1.bin` + autoscripts), `install-emmc` TUI |
| [`hosts/`](hosts/) | Reference hosts (`usb-image`, `emmc`, `emmc-ext4`, `common`) |
| [`examples/`](examples/) | Standalone downstream flake template |
| [`docs/`](docs/) | Troubleshooting, firmware downgrade, UART console, and screenshots |

## References

- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian) & [ophub/u-boot](https://github.com/ophub/u-boot) (`u-boot-n1.bin` and Amlogic autoscripts)
