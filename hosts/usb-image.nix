{ lib, pkgs, ... }:
{
  imports = [
    ../modules/phicomm-n1.nix
    ../modules/usb-image.nix
    ./common.nix
  ];

  # Default credentials for the prebuilt USB installer/rescue image only.
  # Change the password immediately or switch to SSH keys when installing to eMMC.
  users.users.root.initialPassword = "phicomm-n1";
  services.openssh.settings = {
    PermitRootLogin = lib.mkForce "yes";
    PasswordAuthentication = lib.mkForce true;
    KbdInteractiveAuthentication = lib.mkForce true;
  };

  environment.systemPackages = with pkgs; [
    btrfs-progs
    dosfstools
    e2fsprogs
    iw
    parted
  ];
}
