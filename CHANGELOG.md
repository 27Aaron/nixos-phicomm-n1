# Changelog

## [Unreleased]

## [0.3.1] - 2026-12-23

### 🔄 Changed
- Derived default persistent Ethernet and Wi-Fi MACs under Phicomm's IEEE OUI (`fc:7c:02`, consecutive even/odd pair per device) via udev instead of locally-administered addresses, so routers (e.g., OPNsense, OpenWrt) identify `Phicomm (Shanghai) Co., Ltd.` in ARP tables across both NetworkManager and non-NetworkManager setups.

### 🐛 Fixed
- Preserved predictable interface naming (`end0`) in `10-phicomm-n1-ethernet.link` when `hardware.phicommN1.ethernet.macAddress` is explicitly set (previously fell back to `eth0`).

## [0.3.0] - 2026-12-23

### ✨ Added
- `templates.default` so downstream repositories can be scaffolded with `nix flake new -t github:27Aaron/nixos-phicomm-n1`.
- `hardware.phicommN1.ethernet.macAddress` to override `end0`'s MAC, with automatic persistent MAC derivation from the hardware serial when unset.
- `hardware.phicommN1.media.enable` (Mali-450 regulator DT overlay, Mesa Lima, and S905D VDEC firmware) and `hardware.phicommN1.usbOtg.enable` (USB peripheral gadget DT overlay).
- `hardware.phicommN1.uboot.syncEmmc` to atomically synchronize `/boot/emmc_autoscript` and `/boot/u-boot.emmc` on eMMC rebuilds when changed.
- Local root password prompt and lockout warning in `n1-install-emmc --plain` mode.

### 🔄 Changed
- Preloaded `mmc_block` in `initrd` to speed up eMMC root mounting, and disabled `fonts.fontconfig` and `nix.optimise.automatic` by default under `emmcOptimizations`.
- Disabled SSH `KbdInteractiveAuthentication` in reference eMMC configs (keeping password login enabled on the USB installer).
- Pre-created NOCOW `/var/log/journal` on Btrfs and seeded `systemd-timesyncd`'s clock in `n1-install-emmc` for cleaner first-boot behavior.

### 🐛 Fixed
- Preloaded `reset_gpio` in `initrd` to eliminate the 10-second `sdio-pwrseq` deferred-probe delay on Wi-Fi startup.
- Blacklisted unused `btsdio` so BCM43455 SDIO function 3 no longer loads the kernel Bluetooth stack when Bluetooth is disabled.
- Guarded `phicomm-n1-btrfs-scrub` stop cancellation to prevent spurious errors on normal completion, and marked unsupported `wifi-p2p` unmanaged in NetworkManager.
- Cached network status across TUI renders and used UTF-8-safe width truncation in `n1-install-emmc`.
- Removed broken `--build-host localhost` flags from `nixos-rebuild` remote update commands (fails under `nixos-rebuild-ng`).

## [0.2.0] - 2026-12-23

### ✨ Added
- Optional `ext4` root filesystem support in `n1-install-emmc` (`--fs ext4`) alongside `.#emmc-ext4` and `usbImage.emmcExt4System`.
- `hardware.phicommN1.led.trigger` to control the front white status LED (e.g. `"none"` to turn off, `"heartbeat"`, `"mmc1"`).
- `hardware.phicommN1.wifi.sdioIrq` to enable hardware SDIO interrupts for higher Wi-Fi throughput and lower idle polling.
- `hardware.phicommN1.headless.enable` to disable display, GPU, VDEC, audio, and IR modules and shrink CMA to 16 MiB.
- `--dry-run` flag in `n1-install-emmc` to preview the interactive installer without touching disks.

### 🔄 Changed
- **BREAKING**: `hardware.phicommN1.bluetooth.enable` now defaults to `false`; set it to `true` explicitly to enable onboard Bluetooth.
- Rewrote `n1-install-emmc` in Go with BubbleTea v2 for flicker-free rendering, `Esc` step-back navigation, and live install progress.
- Armed the 60s SoC hardware watchdog on cold boot and preloaded `pwm_meson` in `initrd` to eliminate boot probe delays.
- Tuned 2 GB RAM / 8 GB eMMC defaults (`cma=64M`, `100%` zram, `systemd-oomd`, bounded journald, and monthly Btrfs scrub).
- Derived a unique per-device `stable` Wi-Fi MAC under NetworkManager when `wifi.macAddress` is unset to avoid NVRAM MAC collisions.
- Trimmed ~208 MiB from system closures and enabled long-range `zstd` image compression, shrinking `usbImage` from ~495 MiB to ~360 MiB.

### 🐛 Fixed
- Prevented accidental login lockouts in `n1-install-emmc` when neither SSH keys nor a root password are configured.

## [0.1.1] - 2026-12-22

### 🐛 Fixed
- Fixed TUI border artifacts after scrolling, confirmation card centering, and `lsblk` eMMC size formatting in `n1-install-emmc`.

## [0.1.0] - 2026-12-22

### ✨ Added
- `hardware.phicommN1` NixOS module for Phicomm N1 (Amlogic S905D) with mainline DTB, `extlinux` boot, `zram`, and eMMC optimizations.
- Minimal BCM43455 Wi-Fi and Bluetooth firmware package with optional `wifi.macAddress` override and `uart_A` Bluetooth DT overlay.
- Declarative `nixosModules.usb-image` (`usbImage`) bundling secondary mainline U-Boot and Amlogic multi-boot autoscripts.
- Offline `n1-install-emmc` TUI wizard to install NixOS onto internal 8 GB eMMC while preserving the stock bootloader and Wi-Fi profiles.
- Downstream `examples/` flake template and bilingual installation and troubleshooting guides.

[Unreleased]: https://github.com/27Aaron/nixos-phicomm-n1/compare/v0.3.1...HEAD
[0.3.1]: https://github.com/27Aaron/nixos-phicomm-n1/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/27Aaron/nixos-phicomm-n1/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/27Aaron/nixos-phicomm-n1/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/27Aaron/nixos-phicomm-n1/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/27Aaron/nixos-phicomm-n1/releases/tag/v0.1.0
