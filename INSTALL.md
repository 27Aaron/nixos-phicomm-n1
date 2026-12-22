# Installation Guide

English · [简体中文](INSTALL.zh-CN.md) · [Back to README](README.md)

This guide installs NixOS onto the internal 8 GB eMMC of a Phicomm N1 with Btrfs `compress=zstd`. The USB image bundles both the NixOS live environment and the offline `emmc` closure, along with the `n1-install-emmc` installer — no Armbian image or on-device compilation required.

## Boot Chain

Phicomm N1 ships with a 2015 Amlogic Android U-Boot that cannot boot UEFI or parse `extlinux.conf`. This setup chainloads the mainline-based secondary U-Boot (`u-boot-n1.bin`, U-Boot 2021.07 with Distro Boot) from the FAT32 boot partition:

- **USB boot:** Stock U-Boot -> `s905_autoscript` -> `u-boot.ext` (`u-boot-n1.bin`) -> `/boot/extlinux/extlinux.conf` on ext4 rootfs (or `/extlinux/extlinux.conf` on FAT32)
- **eMMC boot:** Stock U-Boot -> `emmc_autoscript` -> `u-boot.emmc` (`u-boot-n1.bin`) -> `/extlinux/extlinux.conf` on `BOOT_EMMC`

## Prerequisites

- A Phicomm N1 on stock firmware `<= V2.19` (if `>= V2.22`, see [docs/debug.md](docs/debug.md) to downgrade `bootloader`, `boot`, and `recovery` first).
- A USB flash drive (`>= 4 GB`; 8–32 GB recommended; will be wiped).
- Ethernet cable or HDMI + keyboard for initial login.
- *(Optional, for custom builds & remote updates)* An `aarch64-linux` NixOS host such as Apple Silicon macOS + OrbStack (`orb create nixos nixos`).

## Phase 1: Get or Build the NixOS USB Image

> [!TIP]
> **OrbStack on macOS:** Avoid passing cheap USB 2.0 flash drives through OrbStack's virtual xHCI (some controllers hit SCSI I/O resets). Download or build `.img.zst` on local SSD and flash it with native macOS `dd`.

Download `nixos-phicomm-n1-usb.img.zst` from [GitHub Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) (default login: `root` / `phicomm-n1`), or build it yourself on an `aarch64-linux` NixOS host:

```bash
nix build .#packages.aarch64-linux.usbImage
```

Decompress and flash the image (~490 MB compressed) to your USB drive:

```bash
# macOS example (replace diskX with your actual external disk)
diskutil unmountDisk /dev/diskX
zstd -d -c nixos-phicomm-n1-usb.img.zst | sudo dd of=/dev/rdiskX bs=4M status=progress
sync
diskutil eject /dev/diskX
```

> [!WARNING]
> The prebuilt USB image uses `root` / `phicomm-n1` for initial console and SSH login. Change the password immediately or use SSH keys when installing to eMMC.

## Phase 2: Boot NixOS from USB

> [!IMPORTANT]
> **`usb 0` pitfall:** Keep only the NixOS USB drive plugged into the port closest to HDMI during first USB boot. Unplug extra USB devices (such as wireless keyboard receivers) until NixOS finishes booting if you hit a black screen.

1. Plug the NixOS USB drive into the port closest to HDMI.
2. If the N1 is still on stock Android `<= V2.19`, trigger USB boot via ADB (the first boot runs `aml_autoscript` to save multi-boot variables and reboots once automatically):
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot update
   ```
   *(If multi-boot was already enabled earlier, simply power cycle the N1 with the USB drive inserted.)*
3. Log in as `root` / `phicomm-n1` via SSH (`ssh root@<n1-ip>`) or HDMI console.
4. *(Optional, for pure Wi-Fi setup)* Connect to Wi-Fi via `nmtui` or `nmcli` — `n1-install-emmc` migrates saved NetworkManager profiles to eMMC automatically:
   ```bash
   nmtui
   # or: nmcli dev wifi connect "<SSID>" password "<PASSWORD>"
   ```

## Phase 3: Install NixOS onto Internal 8 GB eMMC

### Option A: One-Command Offline Install (Recommended)

Run the bundled installer directly on the N1. You can fetch your SSH public keys directly from GitHub or an HTTPS URL (like `setup-alpine`), or let the interactive prompt ask you:

```bash
# Fetch SSH keys from https://github.com/<user>.keys
n1-install-emmc --github-user <your-github-username>

# Or fetch from any HTTPS URL
n1-install-emmc --ssh-key-url https://example.com/id_ed25519.pub

# Or run interactively (prompts for gh:<user>, HTTPS URL, or skip)
n1-install-emmc
```

What `n1-install-emmc` does automatically:
1. Auto-detects the internal eMMC (`mmcblk*` with `MMC` sysfs type) and refuses to run if already booted from eMMC.
2. Fetches and validates SSH public keys (if given via `--github-user`, `--ssh-key-url`, interactive prompt, or existing `/root/.ssh/authorized_keys`) and prints their fingerprints.
3. Backs up the first 4 MiB onboard bootloader, writes the Phicomm N1 MBR layout (`68..580 MiB` FAT32 `BOOT_EMMC`, `800 MiB..100%` Btrfs `NIXOS_ROOT`), and restores the bootloader sectors (`0..444` and `1..8191`) without touching the new MBR table. *(Pass `--keep-partitions` if your eMMC already has an `armbian-install` MBR layout.)*
4. Copies `emmc_autoscript`, `u-boot-n1.bin`, and `u-boot.emmc` onto `BOOT_EMMC`.
5. Installs the bundled `emmc` NixOS closure offline with Btrfs `compress=zstd` (~730 MB used out of 6.5 GB).
6. Writes `/root/.ssh/authorized_keys`, migrates any saved `nmtui` Wi-Fi profiles, and prompts for a local root password.

When finished:

```bash
poweroff
```

Unplug the USB drive and power on the N1 — it now boots NixOS independently from the internal 8 GB eMMC.

### Option B: Install Your Own Flake Closure

If you built a customized `emmc` configuration on an `aarch64-linux` host (see [`examples/`](examples/)):

```bash
# On your aarch64-linux build host:
EMMC_SYS=$(nix build .#nixosConfigurations.n1-emmc.config.system.build.toplevel --no-link --print-out-paths)
echo "$EMMC_SYS"
nix-store --export $(nix-store -qR "$EMMC_SYS") \
  | ssh root@<n1-ip> 'nix-store --import >/dev/null'

# Then on the N1:
n1-install-emmc --system "<store-path-from-above>"
poweroff
```

## Verification & Remote Updates

After booting from eMMC without the USB drive:

```bash
uname -a
df -h / /boot
ip -br a
bluetoothctl show
```

For future updates, always build on an `aarch64-linux` host and push over SSH (never build on the N1's 2 GB RAM):

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```

For troubleshooting, `>= V2.22` downgrade, UART serial debugging, or USB rescue steps, see [docs/debug.md](docs/debug.md).
