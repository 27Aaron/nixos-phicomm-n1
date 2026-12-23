{ lib, ... }:
{
  networking = {
    hostName = lib.mkDefault "phicomm-n1";
    networkmanager.enable = true;
  };

  time.timeZone = lib.mkDefault "Asia/Shanghai";

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # Replace with your own SSH public key before installing.
  users.users.root.openssh.authorizedKeys.keys = [
    # "ssh-ed25519 AAAA... user@host"
  ];

  # Optionally set your N1's real MAC address(es) from the bottom sticker:
  # hardware.phicommN1.ethernet.macAddress = "fc:7c:02:xx:xx:xx";
  # hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  system.stateVersion = "26.11";
}
