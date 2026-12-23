# Downstream Usage Example

Create a standalone Phicomm N1 NixOS repository directly from the flake template:

```bash
nix flake new -t github:27Aaron/nixos-phicomm-n1 ~/my-phicomm-n1
cd ~/my-phicomm-n1
```

## 1. Edit `configuration.nix`

1. Add your SSH public key to `users.users.root.openssh.authorizedKeys.keys`.
2. Optionally set `hardware.phicommN1.ethernet.macAddress` and/or `hardware.phicommN1.wifi.macAddress` to the MAC printed on the bottom sticker of your N1.
3. Adjust `networking.hostName`, `time.timeZone`, and `environment.systemPackages`.

## 2. Build a Bootable USB Image (Pure Nix)

On an `aarch64-linux` host (e.g. an OrbStack NixOS VM on Apple Silicon macOS):

```bash
nix build .#packages.aarch64-linux.usbImage
zstd -d -c result/sd-image/*.img.zst | sudo dd of=/dev/rdiskX bs=4M status=progress
```

## 3. Deploy Updates to Internal eMMC

Once installed to the internal 8GB eMMC (see the root [README.md](../README.md)), push updates remotely without compiling on the N1:

```bash
nixos-rebuild switch \
  --flake .#n1-emmc \
  --target-host root@<n1-ip>
```
