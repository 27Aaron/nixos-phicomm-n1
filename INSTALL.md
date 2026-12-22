# Installation Guide

English · [简体中文](INSTALL.zh-CN.md) · [Back to README](README.md)

This guide installs NixOS onto the internal 8 GB eMMC of a Phicomm N1 with Btrfs `compress=zstd`. The workflow was verified using an **Apple Silicon Mac + OrbStack (`aarch64-linux` NixOS VM)** so every build runs natively without cross-compilation or QEMU emulation. Any native `aarch64-linux` NixOS host works identically.

## Boot Chain

Phicomm N1 ships with a 2015 Amlogic Android U-Boot that cannot boot UEFI or parse `extlinux.conf`. This setup chainloads the mainline-based secondary U-Boot (`u-boot-n1.bin`, U-Boot 2021.07 with Distro Boot) from the FAT32 boot partition:

- **USB boot:** Stock U-Boot -> `s905_autoscript` -> `u-boot.ext` (`u-boot-n1.bin`) -> `/extlinux/extlinux.conf` (managed by NixOS `generic-extlinux-compatible`)
- **eMMC boot:** Stock U-Boot -> `emmc_autoscript` -> `u-boot.emmc` (`u-boot-n1.bin`) -> `/extlinux/extlinux.conf`

## Prerequisites

- A Phicomm N1 on stock firmware `<= V2.19` (if `>= V2.22`, downgrade `bootloader`, `boot`, and `recovery` via fastboot first).
- A USB flash drive (`>= 4 GB`; 8–32 GB recommended; will be wiped).
- An Ethernet cable (recommended for initial SSH setup).
- An `aarch64-linux` NixOS build host (e.g. `orb create nixos nixos` on Apple Silicon macOS).
- Your SSH public key added to [`hosts/common.nix`](hosts/common.nix) if you plan to use the bundled `emmc` configuration for declarative updates (or pass `--ssh-key` during Phase 2 and copy `/root/.ssh/authorized_keys` in Phase 4).

## Phase 1: Bootstrap eMMC Layout with Armbian

The stock Android eMMC lacks a standard MBR partition table. `armbian-install` initializes the MBR layout, `BOOT_EMMC` FAT32 partition, `emmc_autoscript`, and `u-boot-n1.bin`:

1. Download the `amlogic_s905d` server image from [ophub/amlogic-s9xxx-armbian Releases](https://github.com/ophub/amlogic-s9xxx-armbian/releases), decompress it, and flash it to your USB drive (`dd bs=4M`).
2. Plug the USB drive into the N1 USB port closest to HDMI and trigger USB boot via ADB:
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot update
   ```
3. Log into Armbian via SSH (default `root` / `1234`) and run:
   ```bash
   armbian-install
   ```
   Select model **`101`** (Phicomm-N1) and **`1`** (ext4; reformatted to Btrfs for NixOS in Phase 4).
4. Run `poweroff`, unplug the USB drive, and power cycle to verify the N1 boots Armbian independently from eMMC.

## Phase 2: Get or Build the NixOS USB Boot Image

> [!TIP]
> **OrbStack on macOS:** Avoid passing cheap USB 2.0 flash drives through OrbStack's virtual xHCI (some controllers hit SCSI I/O resets). Build or download the `.img.zst` image on macOS/SSD and flash it with native macOS `dd`.

You can either download a prebuilt `nixos-phicomm-n1-usb.img.zst` from [GitHub Releases](https://github.com/27Aaron/nixos-phicomm-n1/releases) (default login: `root` / `phicomm-n1`), or build it yourself inside your `aarch64-linux` NixOS VM (e.g. `orb -m nixos`) with no `sudo`, loopback mounts, or Armbian `.img` required:

```bash
nix build .#packages.aarch64-linux.usbImage
```

Decompress and flash `nixos-phicomm-n1-usb.img.zst` (~466 MB compressed) to your USB drive on the host:

```bash
# macOS example (replace diskX with your actual external disk)
diskutil unmountDisk /dev/diskX
zstd -d -c result/sd-image/*.img.zst | sudo dd of=/dev/rdiskX bs=4M status=progress
sync
diskutil eject /dev/diskX
```

> [!WARNING]
> The prebuilt USB image uses `root` / `phicomm-n1` for initial console and SSH login. Change the password immediately or install a key-only configuration (`emmc`) before exposing the device to untrusted networks.

## Phase 3: Boot NixOS from USB

> [!IMPORTANT]
> **`usb 0` pitfall:** `s905_autoscript` checks `usb 0` for `u-boot.ext`. During USB boot, unplug other USB devices (such as wireless keyboard receivers) and keep only the NixOS USB drive in the port closest to HDMI.

1. Plug in Ethernet and the NixOS USB drive, then power on the N1.
2. Find the `phicomm-n1` IP on your router and log in with your SSH key:
   ```bash
   ssh root@<n1-ip>
   ```
3. Verify Ethernet (`end0`), Wi-Fi (`wlan0`), and eMMC (`/dev/mmcblk1`):
   ```bash
   uname -a
   ip -br a
   lsblk
   ```

## Phase 4: Install NixOS onto Internal eMMC

While booted in USB NixOS, `/dev/mmcblk1` (internal eMMC) is idle and can be replaced directly:

1. **Prepare `/dev/mmcblk1p1` (`BOOT_EMMC`) and format `/dev/mmcblk1p2` as Btrfs** on the N1:
   ```bash
   # Preserve emmc_autoscript and u-boot-n1.bin, create u-boot.emmc, remove old Armbian files
   mkdir -p /tmp/check-boot /tmp/n1-uboot-keep
   mount /dev/mmcblk1p1 /tmp/check-boot
   cp /tmp/check-boot/emmc_autoscript /tmp/check-boot/u-boot-n1.bin /tmp/n1-uboot-keep/
   rm -rf /tmp/check-boot/*
   cp /tmp/n1-uboot-keep/* /tmp/check-boot/
   cp /tmp/n1-uboot-keep/u-boot-n1.bin /tmp/check-boot/u-boot.emmc
   umount /tmp/check-boot

   # Format root partition as Btrfs with zstd compression
   mkfs.btrfs -f -L NIXOS_ROOT /dev/mmcblk1p2
   mkdir -p /mnt
   mount -t btrfs -o compress=zstd,noatime /dev/mmcblk1p2 /mnt
   mkdir -p /mnt/boot
   mount -t vfat /dev/mmcblk1p1 /mnt/boot
   ```

2. **Build the `emmc` closure on your `aarch64-linux` host and stream it to the N1** (zero compilation on the N1):
   ```bash
   EMMC_SYS=$(nix build .#nixosConfigurations.emmc.config.system.build.toplevel --no-link --print-out-paths)
   echo "$EMMC_SYS"
   nix-store --export $(nix-store -qR "$EMMC_SYS") \
     | ssh root@<n1-ip> 'nix-store --store /mnt --import >/dev/null'
   ```

3. **Register profile, install `extlinux.conf`, copy SSH key, and unmount** on the N1:
   ```bash
   EMMC_SYS="<store-path-from-step-2>"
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

4. **Unplug the USB drive** and power on the N1. It boots NixOS independently from the internal 8 GB eMMC.
5. Connect to Wi-Fi (optional) and verify Bluetooth and disk usage:
   ```bash
   nmcli dev wifi connect "<SSID>" password "<PASSWORD>"
   bluetoothctl list
   df -h / /boot
   ```

## Remote Updates

Do not build on the N1 (2 GB RAM). Build on an `aarch64-linux` host and deploy over SSH:

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```
