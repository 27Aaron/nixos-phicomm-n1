{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:

let
  cfg = config.hardware.phicommN1.usbImage;
  n1Uboot = pkgs.callPackage ../pkgs/uboot.nix { };
  installEmmcPkg = pkgs.callPackage ../pkgs/install-emmc.nix {
    inherit n1Uboot;
    inherit (cfg) emmcSystem emmcExt4System;
  };
in
{
  imports = [
    "${modulesPath}/installer/sd-card/sd-image.nix"
  ];

  options.hardware.phicommN1.usbImage = {
    emmcSystem = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      description = "Optional NixOS Btrfs eMMC system toplevel pre-bundled into the USB image for offline n1-install-emmc installation.";
    };

    emmcExt4System = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = null;
      description = "Optional NixOS ext4 eMMC system toplevel pre-bundled into the USB image for offline n1-install-emmc installation.";
    };
  };

  config = {
    # sd-image.nix sets hardware.enableAllHardware = true; override it so we don't pull
    # the ~600MB linux-firmware package when building a minimal N1 USB image.
    hardware.enableAllHardware = lib.mkOverride 90 false;

    image = {
      baseName = lib.mkDefault "nixos-phicomm-n1-usb";
      extension = lib.mkForce "img.zst";
    };

    environment.systemPackages = [ installEmmcPkg ];

    sdImage = {
      # Skip sd-image.nix's intermediate rootfs compress+decompress pass and bare zstd -3,
      # compressing the final image once with a 128 MiB long-range deduplication window
      # (natively supported by plain `zstd -d` without extra flags).
      compressImage = false;

      postBuildCommands = ''
        ${pkgs.zstd}/bin/zstd -T$NIX_BUILD_CORES -19 --ultra --long=27 --rm "$img"
        sed -i 's/\.img$/.img.zst/' "$out/nix-support/hydra-build-products"
      '';

      # Pre-bundle the eMMC system closure(s) when configured (shared store paths deduplicate automatically)
      storePaths =
        lib.optional (cfg.emmcSystem != null) cfg.emmcSystem
        ++ lib.optional (cfg.emmcExt4System != null) cfg.emmcExt4System;

      # 4 MiB gap + 32 MiB FAT32 partition for Amlogic autoscripts and u-boot.ext (~1.4 MB)
      firmwarePartitionOffset = lib.mkDefault 4;
      firmwareSize = lib.mkDefault 32;
      firmwarePartitionName = lib.mkDefault "BOOT";

      populateFirmwareCommands = ''
        cp -L ${n1Uboot}/aml_autoscript firmware/
        cp -L ${n1Uboot}/s905_autoscript firmware/
        cp -L ${n1Uboot}/u-boot.ext firmware/
      '';

      # Partition 2 (ext4, marked bootable by sd-image.nix) holds /boot/extlinux/extlinux.conf
      # which u-boot-n1.bin loads natively via Distro Boot (ext4load).
      populateRootCommands = ''
        mkdir -p ./files/boot
        ${config.boot.loader.generic-extlinux-compatible.populateCmd} -c ${config.system.build.toplevel} -d ./files/boot
      '';
    };
  };
}
