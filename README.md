# nixos-phicomm-n1

[中文文档 (README.zh-CN.md)](./README.zh-CN.md)

Declarative NixOS hardware module, minimal BCM43455 firmware bundle, and verified eMMC installation guide for the **Phicomm N1 (Amlogic S905D)**.

Tested on mainline Linux `6.18` (`nixos-unstable`), booting independently from the internal 8GB eMMC with Btrfs `compress=zstd` (~730 MB used out of 6.5 GB).

## Hardware Support

| Component | Status | Notes |
|---|---|---|
| CPU / RAM | Verified | Amlogic S905D (`aarch64-linux`), 2GB DDR3 + zram |
| Gigabit Ethernet | Verified | Mainline DTB `amlogic/meson-gxl-s905d-phicomm-n1.dtb` (`end0`, IPv4 + IPv6) |
| Internal eMMC (8GB) | Verified | Recognized as `/dev/mmcblk1` on mainline 6.18; ~730 MB used with Btrfs `compress=zstd` |
| USB 2.0 | Verified | USB boot, rootfs, and HID peripherals |
| HDMI Console | Verified | Native `tty0` console output |
| Wi-Fi (BCM43455) | Verified | Minimal ~680 KB firmware bundle derived from `pkgs.raspberrypiWirelessFirmware` (2.4GHz & 5GHz), supports per-device MAC override |
| Bluetooth (BCM43455) | Verified | Enabled via built-in NixOS Device Tree Overlay (`uart_A` + `brcm,bcm43438-bt`) and `BCM4345C0.hcd` (`hci0`) |

## Boot Chain Architecture

Phicomm N1 ships with a 2015 Amlogic Android U-Boot that cannot directly boot UEFI or parse `extlinux.conf`. This setup chainloads the mainline-based secondary U-Boot (`u-boot-n1.bin`, U-Boot 2021.07 with Distro Boot) from the FAT32 boot partition:

- **USB boot**: Stock U-Boot -> `s905_autoscript` -> `u-boot.ext` (`u-boot-n1.bin`) -> `/extlinux/extlinux.conf` (managed by NixOS `generic-extlinux-compatible`)
- **eMMC boot**: Stock U-Boot -> `emmc_autoscript` -> `u-boot.emmc` (`u-boot-n1.bin`) -> `/extlinux/extlinux.conf`

## Using as a Flake Module

Add this repository as a flake input in your own NixOS configuration:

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

### Module Options (`hardware.phicommN1.*`)

| Option | Type | Default | Description |
|---|---|---|---|
| `hardware.phicommN1.wifi.enable` | `bool` | `true` | Install the ~680 KB BCM43455 Wi-Fi firmware bundle |
| `hardware.phicommN1.wifi.macAddress` | `nullOr str` | `null` | Override `macaddr=` in `brcmfmac43455-sdio.phicomm,n1.txt` to avoid duplicate default MACs |
| `hardware.phicommN1.bluetooth.enable` | `bool` | `true` | Enable BlueZ, bundle `BCM4345C0.hcd`, and apply the `uart_A` Bluetooth DT overlay |
| `hardware.phicommN1.emmcOptimizations.enable` | `bool` | `true` | Enable zram, disable docs/channels/nixpkgs registry bundling, auto-optimise store, weekly GC, and 64MB journald cap |

Key space optimizations built into `modules/phicomm-n1.nix`:
- Filters copied DTBs via `hardware.deviceTree.filter = "*phicomm-n1*.dtb"` (~96 MB `/boot` usage instead of >210 MB).
- Avoids bundling the ~600 MB `linux-firmware` package and the ~400 MB `nixpkgs` source tree onto the 8GB eMMC.

## Installation Guide (Internal 8GB eMMC)

The workflow below was verified using an **Apple Silicon Mac + OrbStack (`aarch64-linux` NixOS VM)** so every Nix build runs natively without cross-compilation or QEMU emulation. Any native `aarch64-linux` NixOS machine works identically.

### Prerequisites

- A Phicomm N1 on stock firmware `<= V2.19` (if `>= V2.22`, downgrade `bootloader`, `boot`, and `recovery` via fastboot first).
- A USB flash drive (>= 4 GB; 8–32 GB recommended; will be wiped).
- An Ethernet cable (recommended for initial SSH setup).
- An `aarch64-linux` NixOS build host (e.g., `orb create nixos nixos` on Apple Silicon macOS).

### Phase 1: Bootstrap eMMC Layout with Armbian

The stock Android eMMC lacks a standard MBR partition table. Using `armbian-install` safely initializes the MBR table, `BOOT_EMMC` FAT32 partition, `emmc_autoscript`, and `u-boot-n1.bin`:

1. Download the latest `amlogic_s905d` server image from [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian/releases), decompress it, and flash it to your USB drive (`dd bs=4M`).
2. Plug the USB drive into the N1 USB port closest to HDMI and trigger USB boot via ADB:
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot update
   ```
3. Log into Armbian via SSH (default `root` / `1234`) and run:
   ```bash
   armbian-install
   ```
   Select model **`101`** (Phicomm-N1) and **`1`** (ext4; it will be reformatted to Btrfs for NixOS in Phase 4).
4. Run `poweroff`, unplug the USB drive, and power cycle to verify the N1 boots Armbian independently from eMMC.

### Phase 2: Build the NixOS USB Boot Image

> **Tip for OrbStack on macOS:** Avoid passing cheap USB 2.0 flash drives through OrbStack's virtual xHCI (some controllers hit SCSI I/O resets). Building a local loopback `.img` inside OrbStack on SSD and flashing it with native macOS `dd` is both faster and completely reliable.

Inside your `aarch64-linux` NixOS VM (e.g. `orb -m nixos`):

```bash
chmod +x ./scripts/build-usb-image.sh
./scripts/build-usb-image.sh \
  --armbian-img /path/to/Armbian_amlogic_s905d.img \
  --out /tmp/nixos-n1-usb.img \
  --ssh-key /path/to/your_id_ed25519.pub
```

Flash `/tmp/nixos-n1-usb.img` (~2.3 GB) to your USB drive on the host:

```bash
# macOS example (replace diskX with your actual external disk)
diskutil unmountDisk /dev/diskX
sudo dd if=/tmp/nixos-n1-usb.img of=/dev/rdiskX bs=4M status=progress
sync
diskutil eject /dev/diskX
```

### Phase 3: Boot NixOS from USB

> **Important (`usb 0` pitfall):** `s905_autoscript` checks `usb 0` for `u-boot.ext`. During USB boot, **unplug other USB devices (such as wireless keyboard receivers)** and keep only the NixOS USB drive in the port closest to HDMI.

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

### Phase 4: Install NixOS (Btrfs `compress=zstd`) onto Internal 8GB eMMC

While booted in USB NixOS, `/dev/mmcblk1` (internal eMMC) is idle and can be cleanly replaced:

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

4. **Unplug the USB drive** and power on the N1. It now boots NixOS independently from the internal 8GB eMMC!
5. Connect to Wi-Fi (optional) and verify Bluetooth:
   ```bash
   nmcli dev wifi connect "<SSID>" password "<PASSWORD>"
   bluetoothctl list
   df -h / /boot
   ```

## Remote Updates

Never build directly on the N1 (2GB RAM). Always build on an `aarch64-linux` machine and deploy over SSH:

```bash
nixos-rebuild switch \
  --flake .#emmc \
  --target-host root@<n1-ip> \
  --build-host localhost
```

## License

MIT
