{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.hardware.phicommN1;
  n1Uboot = pkgs.callPackage ../pkgs/uboot.nix { };
  n1Firmware = pkgs.callPackage ../pkgs/firmware.nix {
    enableWifi = cfg.wifi.enable;
    enableBluetooth = cfg.bluetooth.enable;
    wifiMac = cfg.wifi.macAddress;
  };
  n1VdecFirmware = pkgs.runCommand "phicomm-n1-vdec-firmware" { } ''
    mkdir -p "$out/lib/firmware/meson/vdec"
    cp -L "${pkgs.linux-firmware}"/lib/firmware/meson/vdec/gxl_*.bin "$out/lib/firmware/meson/vdec/"
  '';
  btrfsScrubMounts =
    let
      btrfsFs = lib.filter (fs: fs.fsType == "btrfs") (lib.attrValues config.fileSystems);
      byDevice = lib.groupBy (fs: fs.device) btrfsFs;
    in
    lib.mapAttrsToList (_dev: fss: (builtins.head fss).mountPoint) byDevice;
  btrfsScrubCancel = pkgs.writeShellScript "phicomm-n1-btrfs-scrub-cancel" ''
    if ${pkgs.btrfs-progs}/bin/btrfs scrub status "$1" 2>/dev/null | ${pkgs.gnugrep}/bin/grep -Eq '^[[:space:]]*Status:[[:space:]]+running'; then
      exec ${pkgs.btrfs-progs}/bin/btrfs scrub cancel "$1"
    fi
  '';
  macScript = pkgs.writeShellScript "phicomm-n1-mac" ''
    set -euo pipefail

    role="''${1:-eth}"
    iface="''${2:-''${INTERFACE:-}}"
    [ -n "$iface" ] && [ -r "/sys/class/net/$iface/address" ] || exit 0

    read -r cur_mac < "/sys/class/net/$iface/address"
    first_octet="0x''${cur_mac%%:*}"

    case "$role" in
      eth)
        # Only replace locally-administered (random U-Boot) MACs; preserve any real factory OUI MAC.
        if (( (first_octet & 2) == 0 )); then
          exit 0
        fi
        ;;
      wifi)
        # Only replace the default RPi NVRAM placeholder MAC or locally-administered MACs.
        if [ "$cur_mac" != "b8:27:eb:74:f2:6c" ] && (( (first_octet & 2) == 0 )); then
          exit 0
        fi
        ;;
      *)
        exit 0
        ;;
    esac

    seed=""
    if [ -r /proc/device-tree/serial-number ]; then
      seed="$(${pkgs.coreutils}/bin/tr -dc '[:alnum:]:_-' < /proc/device-tree/serial-number)"
      if [ -z "''${seed//0/}" ]; then
        seed=""
      fi
    fi
    if [ -z "$seed" ] && [ -r /etc/machine-id ]; then
      seed="$(${pkgs.coreutils}/bin/tr -dc '[:xdigit:]' < /etc/machine-id)"
    fi

    mac=""
    if [ -n "$seed" ]; then
      # Derive a deterministic Phicomm OUI (fc:7c:02) MAC pair per device (even LSB for Ethernet,
      # odd +1 for Wi-Fi) so routers identify Phicomm in ARP tables and NICs on the same N1 never collide.
      hash="$(printf 'phicomm-n1:%s\n' "$seed" | ${pkgs.coreutils}/bin/sha256sum)"
      b5=$(( 16#''${hash:4:2} & 254 ))
      if [ "$role" = "wifi" ]; then
        b5=$(( b5 | 1 ))
      fi
      printf -v mac 'fc:7c:02:%s:%s:%02x' "''${hash:0:2}" "''${hash:2:2}" "$b5"
    else
      # Final fallback when neither hardware serial nor machine-id is available:
      # generate once under Phicomm's OUI and persist across reboots.
      state_file="/var/lib/phicomm-n1/''${role}-mac"
      if [ -r "$state_file" ]; then
        read -r mac < "$state_file" || true
      fi
      if [[ ! "$mac" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]]; then
        rand="$(${pkgs.coreutils}/bin/od -An -N3 -tx1 /dev/urandom | ${pkgs.coreutils}/bin/tr -dc '[:xdigit:]')"
        b5=$(( 16#''${rand:4:2} & 254 ))
        if [ "$role" = "wifi" ]; then
          b5=$(( b5 | 1 ))
        fi
        printf -v mac 'fc:7c:02:%s:%s:%02x' "''${rand:0:2}" "''${rand:2:2}" "$b5"
        if ${pkgs.coreutils}/bin/mkdir -p /var/lib/phicomm-n1 2>/dev/null; then
          printf '%s\n' "$mac" > "$state_file" 2>/dev/null || true
        fi
      fi
    fi

    if [ -n "$mac" ] && [ "$mac" != "$cur_mac" ]; then
      ${pkgs.iproute2}/bin/ip link set dev "$iface" address "$mac"
    fi
  '';
in
{
  options.hardware.phicommN1 = {
    ethernet = {
      macAddress = lib.mkOption {
        type = lib.types.nullOr (lib.types.strMatching "^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$");
        default = null;
        example = "fc:7c:02:xx:xx:xx";
        description = ''
          Optional hardware Ethernet MAC address for the onboard Gigabit NIC (end0 / c9410000.ethernet).
          When unset, U-Boot's per-boot random locally-administered MAC is replaced with a persistent
          per-device Phicomm OUI (fc:7c:02) MAC derived from /proc/device-tree/serial-number (or /etc/machine-id).
        '';
      };
    };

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
          When unset, the default RPi NVRAM placeholder MAC is replaced via udev with a persistent
          per-device Phicomm OUI (fc:7c:02) MAC paired (+1) with Ethernet from /proc/device-tree/serial-number (or /etc/machine-id).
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

    media = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Enable Mali-450 GPU acceleration (Mesa Lima + Mali regulator DT overlay) and
          Amlogic S905D hardware video decoding firmware (meson/vdec/gxl_*.bin) without kernel recompilation.
          Incompatible with hardware.phicommN1.headless.enable.
        '';
      };
    };

    usbOtg = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Switch the onboard USB OTG controller (&usb) to peripheral mode (dr_mode = "peripheral")
          for USB gadget functions (e.g. g_ether, g_serial). Disables USB host mode on the OTG port.
        '';
      };
    };

    uboot = {
      syncEmmc = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Keep /boot/emmc_autoscript and /boot/u-boot.emmc synchronized with the module's
          secondary U-Boot package when /boot is a mounted FAT32 eMMC boot partition.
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
          # Load eMMC block driver early so /dev/mmcblk1p2 mounts without waiting for udev coldplug,
          # SoC watchdog before stage-2 PID 1 starts (so /dev/watchdog0 exists immediately), and
          # pwm_meson + reset_gpio early so wifi32k/sdio-pwrseq don't stall in 10s deferred-probe timeout
          kernelModules = [
            "mmc_block"
            "meson_gxbb_wdt"
            "pwm_meson"
            "reset_gpio"
          ];
        };

        # BCM43455 exposes an unused SDIO BT function (sdio:c02v02D0d4345); Phicomm N1 wires Bluetooth
        # over uart_A, never SDIO, so block btsdio to avoid pulling in the ~900 KiB bluetooth stack unused
        blacklistedKernelModules = [ "btsdio" ];
      };

      # Keep NetworkManager from reverting the persistent/configured Ethernet link MAC back to U-Boot's random permaddr
      networking.networkmanager.ethernet.macAddress = lib.mkDefault "preserve";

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

    (lib.mkIf (cfg.ethernet.macAddress != null) {
      systemd.network.links."10-phicomm-n1-ethernet" = {
        matchConfig.Path = "platform-c9410000.ethernet";
        linkConfig = {
          MACAddress = cfg.ethernet.macAddress;
          # Preserve systemd's default predictable naming (end0) instead of falling back to eth0
          NamePolicy = "keep kernel database onboard slot path";
          AlternativeNamesPolicy = "database onboard slot path";
        };
      };
    })

    (lib.mkIf (cfg.ethernet.macAddress == null) {
      # Stabilize U-Boot's per-boot random Ethernet MAC with a persistent Phicomm OUI MAC before NM/networkd bring up end0
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="net", KERNELS=="c9410000.ethernet", RUN+="${macScript} eth $name"
      '';
    })

    (lib.mkIf cfg.wifi.enable {
      # Prevent BCM43455 Wi-Fi power-save latency spikes/SSH drops, preserve the udev/NVRAM Phicomm OUI MAC,
      # and keep NetworkManager from probing the unsupported p2p-dev-wlan0 virtual interface
      networking.networkmanager = {
        unmanaged = [ "type:wifi-p2p" ];
        wifi = {
          powersave = lib.mkDefault false;
          macAddress = lib.mkDefault (if cfg.wifi.macAddress != null then "permanent" else "preserve");
        };
      };
    })

    (lib.mkIf (cfg.wifi.enable && cfg.wifi.macAddress == null) {
      # Replace the shared RPi NVRAM placeholder MAC (b8:27:eb:74:f2:6c) with a per-device Phicomm OUI MAC (+1 from eth)
      services.udev.extraRules = ''
        ACTION=="add", SUBSYSTEM=="net", ATTR{type}=="1", DRIVERS=="brcmfmac", RUN+="${macScript} wifi $name"
      '';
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

    (lib.mkIf cfg.media.enable {
      assertions = [
        {
          assertion = !cfg.headless.enable;
          message = "hardware.phicommN1.media.enable cannot be used together with hardware.phicommN1.headless.enable.";
        }
      ];

      hardware = {
        graphics.enable = lib.mkDefault true;
        firmware = [ n1VdecFirmware ];

        # Mainline meson-gxl-s905d-phicomm-n1.dtb omits mali-supply on &mali, causing lima OPP regulator -ENODEV
        deviceTree.overlays = [
          {
            name = "phicomm-n1-mali-regulator";
            dtsText = ''
              /dts-v1/;
              /plugin/;

              / {
                compatible = "phicomm,n1";
              };

              &{/} {
                vddgpu: regulator-vddgpu {
                  compatible = "regulator-fixed";
                  regulator-name = "mali";
                  regulator-min-microvolt = <950000>;
                  regulator-max-microvolt = <950000>;
                  regulator-boot-on;
                  regulator-always-on;
                };
              };

              &mali {
                mali-supply = <&vddgpu>;
              };
            '';
          }
        ];
      };
    })

    (lib.mkIf cfg.usbOtg.enable {
      hardware.deviceTree.overlays = [
        {
          name = "phicomm-n1-usb-otg";
          dtsText = ''
            /dts-v1/;
            /plugin/;

            / {
              compatible = "phicomm,n1";
            };

            &usb {
              dr_mode = "peripheral";
            };
          '';
        }
      ];
    })

    (lib.mkIf (cfg.uboot.syncEmmc && config.boot.loader.generic-extlinux-compatible.enable) {
      # Keep secondary eMMC U-Boot files in sync across rebuilds without overriding installBootLoader.
      # Guarded on vfat + existing emmc_autoscript so USB live boots (/boot on ext4) are never touched,
      # and uses sha256 comparison + atomic rename so unchanged boots perform zero eMMC writes.
      system.activationScripts.phicommN1EmmcUboot = lib.stringAfter [ "specialfs" ] ''
        if [ -f /boot/emmc_autoscript ] && [ "$(${pkgs.util-linux}/bin/findmnt -no FSTYPE /boot 2>/dev/null || true)" = "vfat" ]; then
          for f in emmc_autoscript u-boot.emmc; do
            src="${n1Uboot}/$f"
            dst="/boot/$f"
            src_hash="$(${pkgs.coreutils}/bin/sha256sum "$src" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
            dst_hash=""
            if [ -f "$dst" ]; then
              dst_hash="$(${pkgs.coreutils}/bin/sha256sum "$dst" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
            fi
            if [ "$src_hash" != "$dst_hash" ]; then
              tmp="/boot/.$f.tmp.$$"
              ${pkgs.coreutils}/bin/cp -L "$src" "$tmp"
              ${pkgs.coreutils}/bin/sync "$tmp"
              ${pkgs.coreutils}/bin/mv -f "$tmp" "$dst"
              ${pkgs.coreutils}/bin/sync /boot
            fi
          done
        fi
      '';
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
                  ExecStop = map (mp: "-${btrfsScrubCancel} ${lib.escapeShellArg mp}") btrfsScrubMounts;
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

      # Disable man/groff/doc generators, fontconfig/freetype, desktop XDG caches, cellular ModemManager,
      # and on-device rebuild tools (updates push remotely via --target-host; nixos-install & nixos-enter remain enabled)
      documentation = {
        enable = lib.mkDefault false;
        doc.enable = lib.mkDefault false;
        info.enable = lib.mkDefault false;
        man.enable = lib.mkDefault false;
        nixos.enable = lib.mkDefault false;
      };

      fonts.fontconfig.enable = lib.mkDefault false;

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
        # Leave nix.optimise.automatic at false: on 2GB RAM + zstd Btrfs eMMC, nix-store --optimise
        # peaks at ~1 GiB memory (page cache + hash table) and reads ~440 MiB for ~5 MiB saved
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
