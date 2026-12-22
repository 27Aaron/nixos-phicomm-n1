{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:

let
  n1Uboot = pkgs.callPackage ../pkgs/uboot.nix { };
in
{
  imports = [
    "${modulesPath}/installer/sd-card/sd-image.nix"
  ];

  # sd-image.nix sets hardware.enableAllHardware = true; override it so we don't pull
  # the ~600MB linux-firmware package when building a minimal N1 USB image.
  hardware.enableAllHardware = lib.mkOverride 90 false;

  image.baseName = lib.mkDefault "nixos-phicomm-n1-usb";

  sdImage = {
    compressImage = lib.mkDefault true;

    # 4 MiB gap + 32 MiB FAT32 partition for Amlogic autoscripts and u-boot.ext (~1.4 MB)
    firmwarePartitionOffset = lib.mkDefault 4;
    firmwareSize = lib.mkDefault 32;
    firmwarePartitionName = lib.mkDefault "BOOT";

    populateFirmwareCommands = ''
      cp ${n1Uboot}/aml_autoscript firmware/
      cp ${n1Uboot}/s905_autoscript firmware/
      cp ${n1Uboot}/emmc_autoscript firmware/
      cp ${n1Uboot}/u-boot-n1.bin firmware/
      cp ${n1Uboot}/u-boot.ext firmware/
    '';

    # Partition 2 (ext4, marked bootable by sd-image.nix) holds /boot/extlinux/extlinux.conf
    # which u-boot-n1.bin loads natively via Distro Boot (ext4load).
    populateRootCommands = ''
      mkdir -p ./files/boot
      ${config.boot.loader.generic-extlinux-compatible.populateCmd} -c ${config.system.build.toplevel} -d ./files/boot
    '';
  };
}
