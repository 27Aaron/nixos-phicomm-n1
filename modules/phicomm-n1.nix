{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.hardware.phicommN1;
  n1Firmware = pkgs.callPackage ../pkgs/firmware.nix {
    enableWifi = cfg.wifi.enable;
    enableBluetooth = cfg.bluetooth.enable;
    wifiMac = cfg.wifi.macAddress;
  };
in
{
  options.hardware.phicommN1 = {
    wifi = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Install minimal BCM43455 Wi-Fi firmware for Phicomm N1.";
      };

      macAddress = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$");
        default = null;
        example = "fc:7c:02:xx:xx:xx";
        description = "Optional hardware Wi-Fi MAC address written into brcmfmac43455-sdio.phicomm,n1.txt to avoid duplicate default MACs.";
      };
    };

    bluetooth = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable Bluetooth support for the onboard BCM43455 chip (BlueZ, BCM4345C0.hcd, and uart_A DT overlay).";
      };
    };

    led = {
      trigger = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "^[a-zA-Z0-9._:-]+$");
        default = null;
        example = "none";
        description = ''
          Optional LED trigger for the front white status LED (n1:white:status).
          Set to "none" to turn it off, or e.g. "heartbeat", "default-on", "mmc1".
        '';
      };
    };

    emmcOptimizations = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable space and memory optimizations suited for 2GB RAM and 8GB eMMC.";
      };
    };
  };

  config = lib.mkMerge [
    {
      nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

      # Mainline U-Boot (u-boot-n1.bin as u-boot.ext / u-boot.emmc) supports Distro Boot via extlinux.conf
      boot = {
        loader = {
          grub.enable = lib.mkDefault false;
          systemd-boot.enable = lib.mkDefault false;
          generic-extlinux-compatible = {
            enable = lib.mkDefault true;
            configurationLimit = lib.mkDefault 3;
          };
        };

        kernelPackages = lib.mkDefault pkgs.linuxPackages;

        kernelParams = [
          "console=ttyAML0,115200n8"
          "console=tty0"
          "no_console_suspend"
        ];

        initrd.availableKernelModules = [
          "meson_gx_mmc"
          "usb_storage"
          "uas"
          "btrfs"
          "ext4"
        ];
      };

      # Enable SoC hardware watchdog (meson_gxbb_wdt -> /dev/watchdog0) to auto-recover from hangs
      systemd.settings.Manager.RuntimeWatchdogSec = lib.mkDefault "60s";

      hardware.deviceTree = {
        enable = true;
        name = "amlogic/meson-gxl-s905d-phicomm-n1.dtb";
        filter = "*phicomm-n1*.dtb";
      };
    }

    (lib.mkIf cfg.wifi.enable {
      # Prevent BCM43455 Wi-Fi power-save latency spikes and SSH drops under NetworkManager
      networking.networkmanager.wifi.powersave = lib.mkDefault false;
    })

    (lib.mkIf (cfg.wifi.enable || cfg.bluetooth.enable) {
      hardware.firmware = [ n1Firmware ];
    })

    (lib.mkIf cfg.bluetooth.enable {
      hardware.bluetooth.enable = lib.mkDefault true;

      # Mainline meson-gxl-s905d-phicomm-n1.dtb leaves uart_A disabled without the BT serdev node
      hardware.deviceTree.overlays = [
        {
          name = "phicomm-n1-bluetooth";
          dtsText = ''
            /dts-v1/;
            /plugin/;

            / {
              compatible = "phicomm,n1";
            };

            &uart_A {
              status = "okay";
              pinctrl-0 = <&uart_a_pins>, <&uart_a_cts_rts_pins>;
              pinctrl-names = "default";
              uart-has-rtscts;

              bluetooth {
                compatible = "brcm,bcm43438-bt";
                shutdown-gpios = <&gpio 96 0>;
                max-speed = <2000000>;
                clocks = <&wifi32k>;
                clock-names = "lpo";
              };
            };
          '';
        }
      ];
    })

    (lib.mkIf (cfg.led.trigger != null) {
      services.udev.extraRules =
        let
          brightnessRule = lib.optionalString (cfg.led.trigger == "none") '', ATTR{brightness}="0"'';
        in
        ''
          ACTION=="add", SUBSYSTEM=="leds", KERNEL=="n1:white:status", ATTR{trigger}="${cfg.led.trigger}"${brightnessRule}
        '';

      systemd.tmpfiles.rules = [
        "w /sys/class/leds/n1:white:status/trigger - - - - ${cfg.led.trigger}"
      ]
      ++ lib.optional (
        cfg.led.trigger == "none"
      ) "w /sys/class/leds/n1:white:status/brightness - - - - 0";
    })

    (lib.mkIf cfg.emmcOptimizations.enable {
      zramSwap.enable = lib.mkDefault true;

      # Tune VM parameters for zram-only swap on 2GB RAM (disable HDD-style swap readahead & double compression)
      boot = {
        kernelParams = [ "zswap.enabled=0" ];
        kernel.sysctl = {
          "vm.page-cluster" = lib.mkDefault 0;
          "vm.swappiness" = lib.mkDefault 180;
        };
        tmp.cleanOnBoot = lib.mkDefault true;
      };

      # Protect SSH responsiveness via PSI pressure on 2GB RAM (avoid root.slice swap-kill with zram swappiness=180)
      # and cap crash dumps on 8GB eMMC
      systemd = {
        oomd.enableSystemSlice = lib.mkDefault true;
        coredump.settings.Coredump.MaxUse = lib.mkDefault "64M";
      };

      documentation.enable = lib.mkDefault false;

      # Avoid pulling the ~600MB linux-firmware package onto an 8GB eMMC by default
      hardware.enableRedistributableFirmware = lib.mkDefault false;

      # Avoid bundling the ~400MB / 100k-file nixpkgs source tree into 8GB eMMC
      nixpkgs.flake = {
        setFlakeRegistry = lib.mkDefault false;
        setNixPath = lib.mkDefault false;
      };

      nix = {
        channel.enable = lib.mkDefault false;
        settings = {
          auto-optimise-store = lib.mkDefault true;
          # Auto-GC during remote deployments if free space drops below 256 MiB
          min-free = lib.mkDefault (256 * 1024 * 1024);
          max-free = lib.mkDefault (1024 * 1024 * 1024);
        };
        gc = {
          automatic = lib.mkDefault true;
          dates = lib.mkDefault "weekly";
          options = lib.mkDefault "--delete-older-than 7d";
        };
      };

      services.fstrim.enable = lib.mkDefault true;

      # Persist bounded journald logs (for post-reboot/watchdog diagnostics) with relaxed sync interval for eMMC longevity
      services.journald.settings.Journal = {
        Storage = lib.mkDefault "persistent";
        SystemMaxUse = lib.mkDefault "32M";
        RuntimeMaxUse = lib.mkDefault "32M";
        SyncIntervalSec = lib.mkDefault "5m";
      };
    })
  ];
}
