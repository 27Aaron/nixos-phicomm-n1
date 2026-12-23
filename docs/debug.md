# Troubleshooting & Debugging

[中文排障文档 (debug.zh-CN.md)](./debug.zh-CN.md)

## 1. Stock Firmware `>= V2.22` Downgrade

Phicomm N1 units on stock Android firmware `<= V2.19` can boot Linux directly from USB via `adb shell reboot update`.

Units on stock firmware `>= V2.22` (such as `V2.25`, `V2.28`) disabled fastboot/update unlocking and require downgrading `bootloader`, `boot`, and `recovery` first:

1. Enable ADB on the N1 Android UI (click the firmware version 4 times).
2. Connect a USB-A to USB-A cable from your host to the N1 USB port closest to HDMI.
3. Reboot into fastboot and flash the community `V2.19` downgrade partition images:
   ```bash
   adb connect <n1-ip>:5555
   adb shell reboot fastboot
   fastboot flash bootloader bootloader.img
   fastboot flash boot boot.img
   fastboot flash recovery recovery.img
   fastboot reboot
   ```

## 2. Black Screen / Fails to Boot from USB

Check these in order:

1. **Unplug other USB devices**: If a wireless keyboard/mouse receiver or USB hub is plugged into the other USB port, stock U-Boot or secondary `u-boot-n1.bin` (`boot_targets=romusb usb0 ...`) may assign the flash drive to `usb 1` instead of `usb 0`. Unplug all other USB peripherals and keep only the NixOS USB drive in the port closest to HDMI.
2. **Check whether NixOS actually booted headless**: Plug in an Ethernet cable and watch your router's DHCP leases for `phicomm-n1`. If SSH responds, the system booted fine and only HDMI output needs tuning (e.g. adding `video=HDMI-A-1:1920x1080@60e` to `boot.kernelParams`).
3. **Stuck on `Grow the root partition and filesystem to fill the SD card` on first boot**: This is normal `resize2fs` expansion of the ext4 rootfs across the full USB drive. Large or slower USB 2.0 drives (32 GB+) can take **1–3+ minutes** on first boot — wait patiently and do not cut power.
4. **Verify `BOOT` partition files**: Mount partition 1 (`BOOT`, FAT32) on your computer and confirm `aml_autoscript`, `s905_autoscript`, and `u-boot.ext` exist at the root of the partition, and that no leftover Armbian `boot.scr` or `uEnv.txt` is hijacking boot.
5. **Verify `extlinux.conf`**: Confirm `extlinux/extlinux.conf` (on FAT32 `/boot` or ext4 partition 2 `/boot/extlinux/extlinux.conf`) exists and points to valid `Image`, `initrd`, and `amlogic/meson-gxl-s905d-phicomm-n1.dtb` paths.

## 3. Serial Console (UART / USB-TTL)

If boot hangs before networking comes up, connect a **3.3V** USB-to-TTL serial adapter to the internal UART pads on the N1 PCB:

- **Wiring**: `TX -> RX`, `RX -> TX`, `GND -> GND` (**do not connect 3.3V/5V VCC**).
- **Baud rate**: `115200 8N1`, hardware flow control off (`ttyAML0`).
- **Connect from macOS / Linux**:
  ```bash
  screen /dev/tty.usbserial-* 115200
  # or
  picocom -b 115200 /dev/ttyUSB0
  ```

At the U-Boot prompt, press any key to interrupt boot and inspect partitions interactively:

```text
usb start
fatls usb 0:1 /
ext4ls usb 0:2 /boot/extlinux
```

## 4. Wi-Fi & Bluetooth Diagnostics

```bash
# Check kernel driver and firmware loading
dmesg | grep -iE 'brcm|hci|ttyAML|serial0'

# Check Wi-Fi interfaces and scan
ip -br a
nmcli dev status
nmcli dev wifi list

# Check Bluetooth controller (requires the built-in uart_A DT overlay)
ls -la /sys/class/bluetooth
systemctl status bluetooth --no-pager
bluetoothctl show
```

- **Ethernet random MAC**: Mainline secondary U-Boot (`u-boot-n1.bin`) generates a random locally-administered MAC for `end0` on every cold boot. The hardware module automatically replaces it with a persistent per-device Phicomm OUI (`fc:7c:02`) MAC derived from `/proc/device-tree/serial-number` (or `/etc/machine-id`); set `hardware.phicommN1.ethernet.macAddress` if you prefer the exact MAC printed on the bottom sticker.
- **Duplicate Wi-Fi MAC**: The default NVRAM template contains a generic Raspberry Pi placeholder MAC (`b8:27:eb:74:f2:6c`). When `hardware.phicommN1.wifi.macAddress` is unset, a udev rule automatically replaces it with a persistent per-device Phicomm OUI (`fc:7c:02`) MAC paired (`+1`) with Ethernet so routers identify the Phicomm vendor across both NetworkManager and non-NetworkManager setups; set `hardware.phicommN1.wifi.macAddress` to the MAC printed on the bottom sticker if you prefer the exact factory MAC.
- **No `hci0` Bluetooth controller**: Verify that `/proc/device-tree/soc/bus@c1100000/serial@84c0/status` reads `okay` (applied by `phicomm-n1-bluetooth` DT overlay when `hardware.phicommN1.bluetooth.enable = true`).

## 5. 8GB eMMC Space & Rescue Recovery

### Reclaiming Space

```bash
df -h / /boot
btrfs filesystem usage -h /
nix-collect-garbage -d
```

Keep `boot.loader.generic-extlinux-compatible.configurationLimit` at `2` or `3` so `/boot` (`510 MB`) never fills up.

### Rescuing an Unbootable eMMC System

Because the N1 bootloader prioritizes USB (`u-boot.ext`) over eMMC (`u-boot.emmc`):

1. Plug a working NixOS USB drive into the N1 and power on.
2. Mount the internal eMMC (`mmcblk1` on mainline 6.18 / 7.3):
   ```bash
   mkdir -p /mnt
   mount -t btrfs -o compress=zstd /dev/mmcblk1p2 /mnt
   mount -t vfat /dev/mmcblk1p1 /mnt/boot
   ```
3. Inspect or roll back `/mnt/boot/extlinux/extlinux.conf`, or re-run `switch-to-configuration boot` via `nixos-enter --root /mnt`.
