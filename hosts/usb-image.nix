{ pkgs, ... }:
{
  imports = [
    ../modules/phicomm-n1.nix
    ../modules/usb-image.nix
    ./common.nix
  ];

  environment.systemPackages = with pkgs; [
    btrfs-progs
    dosfstools
    iw
    parted
  ];
}
