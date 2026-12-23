{ pkgs, ... }:
{
  imports = [
    ../modules/phicomm-n1.nix
    ./common.nix
  ];

  environment.systemPackages = with pkgs; [
    e2fsprogs
    iw
  ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_ROOT";
    fsType = "ext4";
    options = [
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
}
