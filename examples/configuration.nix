{ pkgs, ... }:
{
  networking = {
    hostName = "phicomm-n1";
    networkmanager.enable = true;
  };

  time.timeZone = "Asia/Shanghai";

  # Optional: override the default Wi-Fi MAC with the sticker on the bottom of your N1
  # hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";

  # Optional: enable onboard BCM43455 Bluetooth (BlueZ + uart_A DT overlay)
  # hardware.phicommN1.bluetooth.enable = true;

  # Optional: control the front white status LED ("none" to turn off, "heartbeat", "mmc1", ...)
  # hardware.phicommN1.led.trigger = "none";

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  # REQUIRED: replace with your own SSH public key before building!
  users.users.root.openssh.authorizedKeys.keys = [
    # "ssh-ed25519 AAAA... user@host"
  ];

  environment.systemPackages = with pkgs; [
    btrfs-progs
    htop
    iw
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  system.stateVersion = "26.11";
}
