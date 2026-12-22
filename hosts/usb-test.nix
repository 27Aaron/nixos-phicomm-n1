{ pkgs, ... }:
{
  imports = [
    ../modules/phicomm-n1.nix
    ./common.nix
  ];

  environment.systemPackages = with pkgs; [
    btrfs-progs
    dosfstools
    iw
    parted
  ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_USB";
    fsType = "ext4";
    options = [ "noatime" ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/BOOT";
    fsType = "vfat";
    options = [
      "fmask=0022"
      "dmask=0022"
    ];
  };
}
