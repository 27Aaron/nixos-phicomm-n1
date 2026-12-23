{ pkgs, ... }:
{
  networking = {
    hostName = "phicomm-n1";
    networkmanager.enable = true;
  };

  time.timeZone = "Asia/Shanghai";

  # Optional: override Ethernet / Wi-Fi MAC with the sticker on the bottom of your N1
  # (when unset, both derive persistent Phicomm OUI fc:7c:02 MACs from the hardware serial)
  # hardware.phicommN1.ethernet.macAddress = "fc:7c:02:xx:xx:xx";
  # hardware.phicommN1.wifi.macAddress = "fc:7c:02:xx:xx:xx";

  # Optional: enable hardware SDIO interrupts (cap-sdio-irq) for higher Wi-Fi throughput & lower idle IRQs
  # hardware.phicommN1.wifi.sdioIrq = true;

  # Optional: enable onboard BCM43455 Bluetooth (BlueZ + uart_A DT overlay)
  # hardware.phicommN1.bluetooth.enable = true;

  # Optional: control the front white status LED ("none" to turn off, "heartbeat", "mmc1", ...)
  # hardware.phicommN1.led.trigger = "none";

  # Optional: disable HDMI/GPU/VDEC/audio/IR modules and shrink CMA to 16 MiB for pure headless servers
  # hardware.phicommN1.headless.enable = true;

  # Optional: enable Mali-450 GPU acceleration & S905D VDEC decode firmware for Kodi/media use (mutually exclusive with headless)
  # hardware.phicommN1.media.enable = true;

  # Optional: switch the OTG USB port to peripheral mode for USB gadget functions (disables host mode on that port)
  # hardware.phicommN1.usbOtg.enable = true;

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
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
