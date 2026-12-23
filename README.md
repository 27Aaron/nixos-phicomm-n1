<h3 align="center">nixos-phicomm-n1</h3>

<p align="center">
  NixOS flake for the <strong>Phicomm N1 (Amlogic S905D)</strong>: mainline Linux, BCM43455 wireless firmware, and an offline USB-to-eMMC installer.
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
  English · <a href="README.zh-CN.md">简体中文</a>
  &nbsp;|&nbsp;
  <a href="INSTALL.md">Install Guide</a> ·
  <a href="docs/debug.md">Troubleshooting</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="https://github.com/27Aaron/nixos-phicomm-n1/releases">Releases</a>
</p>

<p align="center">
  <img src="docs/images/fastfetch.webp" width="680" alt="NixOS 27.05 running Linux 7.3.9 on Phicomm N1" /><br />
  <sub>Phicomm N1 running NixOS 27.05 (Linux 7.3.9) with tmpfs root, 512 MiB zram, and Btrfs eMMC</sub>
</p>

## Highlights

- **Chainloaded Distro Boot:** Stock Amlogic U-Boot loads `u-boot-n1.bin` (`u-boot.ext` / `u-boot.emmc`) to boot mainline NixOS `/extlinux/extlinux.conf` on Linux `6.18` / `7.3`, with atomic eMMC U-Boot sync on rebuilds.
- **Tuned for 2 GB RAM & 8 GB eMMC:** Filters DTBs to `*phicomm-n1*.dtb` (~98 MB `/boot`), skips `linux-firmware` (~600 MB) and bundled `nixpkgs` (~400 MB), and fits a full Btrfs `compress=zstd` install in ~620 MB (~360 MB compressed USB `.img.zst`).
- **Offline eMMC TUI Installer:** Single-binary Go (`BubbleTea v2`) `n1-install-emmc` writes Btrfs or ext4 offline while preserving the onboard bootloader, migrating `nmtui` Wi-Fi profiles, and importing SSH keys over HTTPS.
- **Complete Hardware Integration:** Persistent per-device Phicomm OUI (`fc:7c:02`) GbE & Wi-Fi MACs from hardware serial, ~680 KB BCM43455 Wi-Fi/Bluetooth firmware, 60s hardware watchdog, and opt-in `headless`, `media`, `usbOtg`, and `led` profiles.

## Quick Start

### 1. Install onto Internal eMMC

1. Download `nixos-phicomm-n1-usb.img.zst` from [Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) (or build with `nix build .#packages.aarch64-linux.usbImage`) and flash it to a USB drive.
2. Boot from the USB port closest to HDMI (`root` / `phicomm-n1`) and run `n1-install-emmc`.
3. Power off, unplug the USB drive, and boot directly from the internal 8 GB eMMC.

<p align="center">
  <img src="docs/images/installer.webp" width="680" alt="n1-install-emmc interactive TUI installer walkthrough" /><br />
  <sub>Offline n1-install-emmc TUI: choose Btrfs or ext4, import SSH keys over HTTPS, step back with Esc, and track live progress</sub>
</p>

> See [INSTALL.md](INSTALL.md) for flashing commands and ADB multi-boot activation, or [docs/debug.md](docs/debug.md) for `>= V2.22` downgrade, UART serial debugging, and USB rescue.

### 2. Deploy Remote Updates

Always build on an `aarch64-linux` host (such as Apple Silicon macOS + OrbStack) and push over SSH rather than compiling on the 2 GB N1. Replace `.#emmc` with `.#emmc-ext4` if you installed with `ext4`:

```bash
nixos-rebuild switch --flake .#emmc --target-host root@<n1-ip>
```

## Customization

### Scaffold from Template

Initialize a standalone downstream flake pre-configured for both eMMC deploys and custom USB image builds:

```bash
nix flake new -t github:27Aaron/nixos-phicomm-n1 my-phicomm-n1
```

### Import as a NixOS Module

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
          # Optional: override MAC addresses with the bottom sticker
          # hardware.phicommN1.ethernet.macAddress = "fc:7c:02:xx:xx:xx";
          # hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";
          # hardware.phicommN1.headless.enable = true;
        }
      ];
    };
  };
}
```

### Module Options (`hardware.phicommN1.*`)

| Option | Default | Description |
|---|---|---|
| `ethernet.macAddress` | `null` | Pin `end0` MAC via `systemd.network.links`; unset derives a persistent Phicomm OUI (`fc:7c:02`) MAC from `/proc/device-tree/serial-number` |
| `wifi.enable` | `true` | Bundle BCM43455 firmware, disable powersave, ignore `wifi-p2p` in NetworkManager, and derive a paired Phicomm OUI (`fc:7c:02`) MAC via udev when unset |
| `wifi.macAddress` | `null` | Override `macaddr=` in NVRAM (`brcmfmac43455-sdio.phicomm,n1.txt`) and switch NetworkManager to `permanent` |
| `wifi.sdioIrq` | `false` | Apply `cap-sdio-irq` DT overlay on `sd_emmc_a` to reduce idle SDIO polling IRQs and raise Wi-Fi throughput |
| `bluetooth.enable` | `false` | Enable BlueZ, bundle `BCM4345C0.hcd`, and apply the `uart_A` Bluetooth DT overlay (`hci0`) |
| `led.trigger` | `null` | Trigger for the front white LED (`"none"` to turn off, `"heartbeat"`, `"mmc1"`, etc.) |
| `headless.enable` | `false` | Blacklist HDMI, GPU, VDEC, audio, and IR modules, drop `console=tty0`, and shrink CMA to `16 MiB` |
| `media.enable` | `false` | Enable Mesa Lima (`vddgpu` DT overlay) and S905D `meson/vdec/gxl_*.bin` decode firmware (mutually exclusive with `headless`) |
| `usbOtg.enable` | `false` | Switch `&usb` to `dr_mode = "peripheral"` for USB gadget mode (disables host mode on the OTG port) |
| `uboot.syncEmmc` | `true` | Atomically keep `/boot/emmc_autoscript` and `/boot/u-boot.emmc` in sync on FAT32 eMMC `/boot` (no-op when unchanged) |
| `emmcOptimizations.enable` | `true` | Apply 2 GB RAM and 8 GB eMMC memory, storage, logging, and closure defaults (details below) |

<details>
<summary>What <code>emmcOptimizations.enable</code> configures</summary>

- **Memory & stability:** `cma=64M` (16M when `headless`), `100%` zram `zstd` (`swappiness=180`, `page-cluster=0`, `zswap.enabled=0`), `systemd-oomd` on `system` + `user` slices with `sshd` protected.
- **Storage & longevity:** Weekly `fstrim`, monthly zero-Python Btrfs scrub, `/tmp` clean on boot, persistent `journald` capped at `32M` (`5m` sync), `coredump` capped at `64M`.
- **Closure & Nix GC:** Disables `documentation`, `fonts.fontconfig`, desktop XDG caches, `ModemManager`, on-device rebuild tools, channels, and bundled `nixpkgs`; sets `min-free` (`256M`) / `max-free` (`1G`) and weekly `nh`-compatible GC (`7d`).

</details>

## Hardware Support

| Subsystem | Status & Notes |
|---|---|
| CPU / RAM / Watchdog | Amlogic S905D (`aarch64-linux`), 2 GB DDR3, `schedutil`, thermal sensor, `c8834000.rng`, 60s `meson_gxbb_wdt` |
| eMMC (8 GB) | `/dev/mmcblk1`, 512 MiB FAT32 `/boot` + Btrfs `compress=zstd` (default) or `ext4`, `mmc_block` preloaded in `initrd` |
| Gigabit Ethernet | RTL8211F (`end0`), IPv4 + IPv6, persistent per-device MAC or bottom-sticker override |
| Wi-Fi / Bluetooth | BCM43455 2.4/5 GHz (up to 433 Mbps, `reset_gpio`/`pwm_meson` preloaded, `btsdio` blacklisted); opt-in UART Bluetooth (`hci0`) |
| Display / Media / LED | HDMI `tty0` + audio + IR + CEC; opt-in `headless`, `media` (Lima + VDEC), and `n1:white:status` LED trigger |
| USB 2.0 | USB boot, rootfs, HID peripherals; opt-in `usbOtg` peripheral gadget mode |

## Repository Layout

| Path | Contents |
|---|---|
| [`modules/`](modules/) | Hardware (`nixosModules.default`) and USB image (`nixosModules.usb-image`) modules |
| [`pkgs/`](pkgs/) | `firmware` (BCM43455), `uboot` (`u-boot-n1.bin` + autoscripts), `install-emmc` Go TUI |
| [`hosts/`](hosts/) | Reference hosts (`usb-image`, `emmc`, `emmc-ext4`, `common`) |
| [`examples/`](examples/) | Downstream flake template exported as `templates.default` |
| [`docs/`](docs/) | Troubleshooting, `>= V2.22` downgrade, UART console, and media assets |

## References

- [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian) & [ophub/u-boot](https://github.com/ophub/u-boot) (`u-boot-n1.bin` and Amlogic multi-boot autoscripts)
