{ lib, pkgs, ... }:
{
  imports = [
    ../modules/phicomm-n1.nix
    ./common.nix
  ];

  environment.systemPackages = with pkgs; [
    btrfs-progs
    iw
  ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_ROOT";
    fsType = "btrfs";
    options = [
      "compress=zstd"
      "discard=async"
      "noatime"
    ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/BOOT_EMMC";
    fsType = "vfat";
    options = [
      "fmask=0022"
      "dmask=0022"
      "noatime"
    ];
  };

  services.btrfs.autoScrub = {
    enable = lib.mkDefault true;
    interval = lib.mkDefault "monthly";
  };
}
