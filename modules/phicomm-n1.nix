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
  btrfsScrubMounts =
    let
      btrfsFs = lib.filter (fs: fs.fsType == "btrfs") (lib.attrValues config.fileSystems);
      byDevice = lib.groupBy (fs: fs.device) btrfsFs;
    in
    lib.mapAttrsToList (_dev: fss: (builtins.head fss).mountPoint) byDevice;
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
        description = ''
          Optional hardware Wi-Fi MAC address written into brcmfmac43455-sdio.phicomm,n1.txt.
          When unset, NetworkManager derives a unique per-device stable MAC from /etc/machine-id to avoid default NVRAM MAC collisions.
        '';
      };

      sdioIrq = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable hardware SDIO interrupts (cap-sdio-irq DT overlay on sd_emmc_a) to reduce idle MMC polling interrupts and improve BCM43455 Wi-Fi throughput.";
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

    headless = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Disable HDMI/GPU/VDEC/audio/IR kernel modules and shrink CMA to 16 MiB for headless server deployments.";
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
          "no_console_suspend"
        ]
        ++ lib.optional (!cfg.headless.enable) "console=tty0";

        initrd = {
          availableKernelModules = [
            "meson_gx_mmc"
            "mmc_block"
            "usb_storage"
            "uas"
            "btrfs"
            "ext4"
          ];
          # Load SoC watchdog before stage-2 PID 1 starts (so /dev/watchdog0 exists immediately)
          # and pwm_meson early so wifi32k/sdio-pwrseq don't stall in 10s deferred-probe timeout
          kernelModules = [
            "meson_gxbb_wdt"
            "pwm_meson"
          ];
        };
      };

      # Enable SoC hardware watchdog (meson_gxbb_wdt -> /dev/watchdog0, 16-bit max_timeout=65s) to auto-recover from hangs
      systemd.settings.Manager = {
        RuntimeWatchdogSec = lib.mkDefault "60s";
        RebootWatchdogSec = lib.mkDefault "60s";
      };

      hardware.deviceTree = {
        enable = true;
        name = "amlogic/meson-gxl-s905d-phicomm-n1.dtb";
        filter = "*phicomm-n1*.dtb";
      };
    }

    (lib.mkIf cfg.wifi.enable {
      # Prevent BCM43455 Wi-Fi power-save latency spikes/SSH drops and avoid duplicate RPi NVRAM MACs across multiple N1s
      networking.networkmanager.wifi = {
        powersave = lib.mkDefault false;
        macAddress = lib.mkDefault (if cfg.wifi.macAddress != null then "permanent" else "stable");
      };
    })

    (lib.mkIf (cfg.wifi.enable && cfg.wifi.sdioIrq) {
      hardware.deviceTree.overlays = [
        {
          name = "phicomm-n1-wifi-sdio-irq";
          dtsText = ''
            /dts-v1/;
            /plugin/;

            / {
              compatible = "phicomm,n1";
            };

            &sd_emmc_a {
              cap-sdio-irq;

              wifi@1 {
                compatible = "brcm,bcm4329-fmac";
              };
            };
          '';
        }
      ];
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

    (lib.mkIf cfg.headless.enable {
      boot = {
        kernelParams = [ "cma=16M" ];
        blacklistedKernelModules = [
          "ao_cec"
          "dw_hdmi_i2s_audio"
          "lima"
          "meson_drm"
          "meson_dw_hdmi"
          "meson_ir"
          "meson_vdec"
          "snd_soc_meson_gx_sound_card"
        ];
      };
    })

    (lib.mkIf cfg.emmcOptimizations.enable {
      zramSwap = {
        enable = lib.mkDefault true;
        memoryPercent = lib.mkDefault 100;
      };

      # Tune VM parameters for zram-only swap on 2GB RAM (disable HDD-style swap readahead & double compression)
      # and shrink the DTB's 256 MiB CMA reservation to 64 MiB (ample for 1080p HDMI console) so zram/slab can use the freed 192 MiB
      boot = {
        kernelParams = [
          "zswap.enabled=0"
        ]
        ++ lib.optional (!cfg.headless.enable) "cma=64M";
        kernel.sysctl = {
          "vm.page-cluster" = lib.mkDefault 0;
          "vm.swappiness" = lib.mkDefault 180;
        };
        tmp.cleanOnBoot = lib.mkDefault true;
      };

      # Protect SSH responsiveness via PSI pressure on 2GB RAM (avoid root.slice swap-kill with zram swappiness=180),
      # cap crash dumps, and schedule a zero-Python monthly Btrfs scrub (avoiding the ~141 MiB python3 closure)
      systemd = {
        oomd = {
          enableSystemSlice = lib.mkDefault true;
          enableUserSlices = lib.mkDefault true;
        };
        services = {
          sshd = lib.mkIf (config.services.openssh.enable && !config.services.openssh.startWhenNeeded) {
            serviceConfig = {
              ManagedOOMPreference = lib.mkDefault "avoid";
              OOMScoreAdjust = lib.mkDefault (-500);
            };
          };
          phicomm-n1-btrfs-scrub =
            lib.mkIf (btrfsScrubMounts != [ ] && !config.services.btrfs.autoScrub.enable)
              {
                description = "Monthly Btrfs scrub";
                after = [ "local-fs.target" ];
                unitConfig.RequiresMountsFor = btrfsScrubMounts;
                serviceConfig = {
                  Type = "oneshot";
                  Nice = 19;
                  IOSchedulingClass = "idle";
                  ExecStart = map (
                    mp: "${pkgs.btrfs-progs}/bin/btrfs scrub start -B ${lib.escapeShellArg mp}"
                  ) btrfsScrubMounts;
                  ExecStop = map (
                    mp: "-${pkgs.btrfs-progs}/bin/btrfs scrub cancel ${lib.escapeShellArg mp}"
                  ) btrfsScrubMounts;
                };
              };
        };
        timers.phicomm-n1-btrfs-scrub =
          lib.mkIf (btrfsScrubMounts != [ ] && !config.services.btrfs.autoScrub.enable)
            {
              description = "Monthly Btrfs scrub timer";
              wantedBy = [ "timers.target" ];
              timerConfig = {
                OnCalendar = "monthly";
                Persistent = true;
                RandomizedDelaySec = "6h";
              };
            };
        coredump.settings.Coredump.MaxUse = lib.mkDefault "64M";
      };

      # Disable man/groff/doc generators, desktop XDG caches, cellular ModemManager,
      # and on-device rebuild tools (updates push remotely via --target-host; nixos-install & nixos-enter remain enabled)
      documentation = {
        enable = lib.mkDefault false;
        doc.enable = lib.mkDefault false;
        info.enable = lib.mkDefault false;
        man.enable = lib.mkDefault false;
        nixos.enable = lib.mkDefault false;
      };

      xdg = {
        autostart.enable = lib.mkDefault false;
        icons.enable = lib.mkDefault false;
        mime.enable = lib.mkDefault false;
        sounds.enable = lib.mkDefault false;
      };

      # Override networkmanager.nix's mkDefault (priority 1000) while still allowing explicit user `= true` (priority 100)
      networking.modemmanager.enable = lib.mkOverride 900 false;

      system.tools = {
        nixos-build-vms.enable = lib.mkDefault false;
        nixos-generate-config.enable = lib.mkDefault false;
        nixos-option.enable = lib.mkDefault false;
        nixos-rebuild.enable = lib.mkDefault false;
      };

      # Avoid pulling the ~600MB linux-firmware package onto an 8GB eMMC by default
      hardware.enableRedistributableFirmware = lib.mkDefault false;

      # Avoid bundling the ~400MB / 100k-file nixpkgs source tree into 8GB eMMC
      nixpkgs.flake = {
        setFlakeRegistry = lib.mkDefault false;
        setNixPath = lib.mkDefault false;
      };

      nix = {
        channel.enable = lib.mkDefault false;
        # Deduplicate store paths weekly off-peak instead of synchronous hardlinking during every deploy/install
        optimise = {
          automatic = lib.mkDefault true;
          dates = lib.mkDefault [ "weekly" ];
        };
        settings = {
          # Auto-GC during remote deployments if free space drops below 256 MiB
          min-free = lib.mkDefault (256 * 1024 * 1024);
          max-free = lib.mkDefault (1024 * 1024 * 1024);
        };
        gc = {
          automatic = lib.mkDefault (!config.programs.nh.clean.enable);
          dates = lib.mkDefault "weekly";
          options = lib.mkDefault "--delete-older-than 7d";
        };
      };

      services = {
        fstrim.enable = lib.mkDefault true;

        # Persist bounded journald logs (for post-reboot/watchdog diagnostics) with relaxed sync interval for eMMC longevity
        journald.settings.Journal = {
          Storage = lib.mkDefault "persistent";
          SystemMaxUse = lib.mkDefault "32M";
          RuntimeMaxUse = lib.mkDefault "32M";
          SyncIntervalSec = lib.mkDefault "5m";
        };
      };
    })
  ];
}
