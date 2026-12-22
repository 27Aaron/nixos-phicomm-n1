{
  lib,
  writeShellApplication,
  btrfs-progs,
  coreutils,
  curl,
  dosfstools,
  gnugrep,
  iproute2,
  openssh,
  parted,
  systemd,
  util-linux,
  n1Uboot,
  emmcSystem ? null,
}:

writeShellApplication {
  name = "n1-install-emmc";

  runtimeInputs = [
    btrfs-progs
    coreutils
    curl
    dosfstools
    gnugrep
    iproute2
    openssh
    parted
    systemd
    util-linux
  ];

  meta = {
    description = "Install NixOS (Btrfs compress=zstd) onto the internal 8GB eMMC of Phicomm N1";
    platforms = lib.platforms.linux;
  };

  text = ''
    set -euo pipefail

    DEFAULT_SYSTEM="${if emmcSystem != null then toString emmcSystem else ""}"
    EMMC_DEV=""
    TARGET_SYSTEM="$DEFAULT_SYSTEM"
    SSH_KEY_SOURCE=""
    ASSUME_YES=0
    KEEP_PARTITIONS=0

    usage() {
      cat <<'EOF'
    Usage:
      n1-install-emmc [options]

    Install NixOS onto the internal 8GB eMMC of Phicomm N1 while preserving
    the onboard Amlogic bootloader in sectors 0..8191.

    Options:
      --device DEV         Target eMMC block device (default: auto-detect MMC device)
      --system STORE_PATH  NixOS toplevel store path to install (default: bundled emmc closure)
      --github-user USER   Fetch SSH authorized keys from https://github.com/<USER>.keys
      --ssh-key-url URL    Fetch SSH authorized keys from an HTTPS URL
      --keep-partitions    Keep existing MBR partition table (only reformat p1/p2)
      --yes                Skip interactive confirmation prompt
      -h, --help           Show this help message
    EOF
    }

    while [[ $# -gt 0 ]]; do
      case "$1" in
        --device) EMMC_DEV="$2"; shift 2 ;;
        --system) TARGET_SYSTEM="$2"; shift 2 ;;
        --github-user) SSH_KEY_SOURCE="gh:$2"; shift 2 ;;
        --ssh-key-url) SSH_KEY_SOURCE="$2"; shift 2 ;;
        --keep-partitions) KEEP_PARTITIONS=1; shift ;;
        --yes) ASSUME_YES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Error: unknown argument: $1" >&2; usage; exit 1 ;;
      esac
    done

    if [[ $EUID -ne 0 ]]; then
      echo "Error: n1-install-emmc must be run as root." >&2
      exit 1
    fi

    if [[ -z "$TARGET_SYSTEM" || ! -d "$TARGET_SYSTEM" ]]; then
      echo "Error: target NixOS system closure not found: ''${TARGET_SYSTEM:-<unset>}" >&2
      echo "Pass --system /nix/store/...-nixos-system-... or use the bundled usbImage." >&2
      exit 1
    fi

    # Ensure first-boot sd-image Nix DB registration has finished before validating/installing
    if [[ "$(systemctl is-active register-nix-paths.service 2>/dev/null || true)" == "activating" ]]; then
      echo "==> Waiting for first-boot Nix store registration to finish..."
      while [[ "$(systemctl is-active register-nix-paths.service 2>/dev/null || true)" == "activating" ]]; do
        sleep 1
      done
    fi

    if ! nix-store --check-validity "$TARGET_SYSTEM" >/dev/null 2>&1; then
      echo "Error: $TARGET_SYSTEM is not registered as a valid store path in the local Nix DB." >&2
      echo "Wait for boot initialization to complete or import the closure with nix-store --import." >&2
      exit 1
    fi

    # Auto-detect internal eMMC (mmcblk* whose sysfs type is MMC)
    if [[ -z "$EMMC_DEV" ]]; then
      for dev in /sys/block/mmcblk*; do
        [[ -e "$dev/device/type" ]] || continue
        if [[ "$(cat "$dev/device/type")" == "MMC" ]]; then
          EMMC_DEV="/dev/$(basename "$dev")"
          break
        fi
      done
    fi

    if [[ -z "$EMMC_DEV" || ! -b "$EMMC_DEV" ]]; then
      echo "Error: could not locate internal eMMC block device. Pass --device /dev/mmcblkX." >&2
      lsblk -d -o NAME,SIZE,TYPE,TRAN >&2 || true
      exit 1
    fi

    ROOT_SRC=$(findmnt -no SOURCE / || true)
    if [[ "$ROOT_SRC" == "$EMMC_DEV"* ]]; then
      echo "Error: currently booted from $EMMC_DEV ($ROOT_SRC)." >&2
      echo "Boot from the NixOS USB drive before running n1-install-emmc." >&2
      exit 1
    fi

    has_network() {
      [[ -n "$(ip route show default 2>/dev/null || true)" || -n "$(ip -6 route show default 2>/dev/null || true)" ]]
    }

    fetch_ssh_keys() {
      local src="$1"
      local out_file="$2"
      local raw_file
      raw_file=$(mktemp /tmp/n1-ssh-keys-raw.XXXXXX)

      case "$src" in
        gh:*)
          local user="''${src#gh:}"
          if [[ ! "$user" =~ ^[a-zA-Z0-9-]+$ ]]; then
            rm -f "$raw_file"
            echo "Warning: invalid GitHub username: '$user'" >&2
            return 1
          fi
          if ! has_network; then
            rm -f "$raw_file"
            echo "Warning: no default network route detected. Connect Ethernet or run 'nmtui' first." >&2
            return 1
          fi
          local url="https://github.com/''${user}.keys"
          echo "==> Fetching SSH keys from $url"
          if ! curl -fsSL --connect-timeout 10 --max-time 20 "$url" -o "$raw_file"; then
            rm -f "$raw_file"
            echo "Warning: failed to download keys from $url" >&2
            return 1
          fi
          ;;
        https://*)
          if ! has_network; then
            rm -f "$raw_file"
            echo "Warning: no default network route detected. Connect Ethernet or run 'nmtui' first." >&2
            return 1
          fi
          echo "==> Fetching SSH keys from $src"
          if ! curl -fsSL --connect-timeout 10 --max-time 20 "$src" -o "$raw_file"; then
            rm -f "$raw_file"
            echo "Warning: failed to download keys from $src" >&2
            return 1
          fi
          ;;
        *)
          if [[ ! -f "$src" ]]; then
            rm -f "$raw_file"
            echo "Warning: local key file not found: $src" >&2
            return 1
          fi
          cp "$src" "$raw_file"
          ;;
      esac

      # Keep only valid SSH public key lines to guard against HTML error pages
      grep -E '^(ssh-(ed25519|rsa|dss)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com) ' "$raw_file" > "$out_file" || true
      rm -f "$raw_file"

      if [[ ! -s "$out_file" ]]; then
        echo "Warning: no valid SSH public keys found in $src" >&2
        return 1
      fi

      echo "==> Verified SSH key fingerprints:"
      ssh-keygen -lf "$out_file" || true
      return 0
    }

    case "$EMMC_DEV" in
      *mmcblk*|*nvme*|*loop*) PART_SEP="p" ;;
      *) PART_SEP="" ;;
    esac
    PART_BOOT="''${EMMC_DEV}''${PART_SEP}1"
    PART_ROOT="''${EMMC_DEV}''${PART_SEP}2"

    EMMC_SIZE=$(lsblk -dn -o SIZE "$EMMC_DEV")
    echo "================================================================"
    echo "Phicomm N1 -> Internal eMMC NixOS Installer"
    echo "================================================================"
    echo "Target device : $EMMC_DEV ($EMMC_SIZE)"
    echo "System closure: $TARGET_SYSTEM"
    echo "Boot partition: $PART_BOOT (FAT32, LABEL=BOOT_EMMC, 68..580 MiB)"
    echo "Root partition: $PART_ROOT (Btrfs compress=zstd, LABEL=NIXOS_ROOT, 800 MiB..100%)"
    if [[ -n "$SSH_KEY_SOURCE" ]]; then
      echo "SSH key source: $SSH_KEY_SOURCE"
    fi
    echo "WARNING: ALL DATA ON $EMMC_DEV WILL BE ERASED!"
    echo "================================================================"

    MNT_DIR=$(mktemp -d /tmp/n1-emmc-mnt.XXXXXX)
    BL_BACKUP=$(mktemp /tmp/n1-emmc-bootloader.XXXXXX.bin)
    SSH_KEYS_TMP=$(mktemp /tmp/n1-ssh-keys.XXXXXX)

    cleanup() {
      umount -R "$MNT_DIR" 2>/dev/null || true
      rmdir "$MNT_DIR" 2>/dev/null || true
      rm -f "$BL_BACKUP" "$SSH_KEYS_TMP"
    }
    trap cleanup EXIT

    # Resolve SSH keys before confirmation / wiping eMMC so network/URL errors are caught early
    HAS_SSH_KEYS=0
    if [[ -n "$SSH_KEY_SOURCE" ]]; then
      if fetch_ssh_keys "$SSH_KEY_SOURCE" "$SSH_KEYS_TMP"; then
        HAS_SSH_KEYS=1
      else
        echo "Error: could not load SSH keys from $SSH_KEY_SOURCE." >&2
        exit 1
      fi
    elif [[ -s /root/.ssh/authorized_keys ]]; then
      cp /root/.ssh/authorized_keys "$SSH_KEYS_TMP"
      HAS_SSH_KEYS=1
    elif [[ -t 0 && $ASSUME_YES -eq 0 ]]; then
      echo ""
      echo "SSH public key for root (default eMMC disables SSH password login):"
      if has_network; then
        echo "  - GitHub user : gh:<username>  (fetches https://github.com/<username>.keys)"
        echo "  - HTTPS URL   : https://example.com/id_ed25519.pub"
      else
        echo "  (No network detected — connect Ethernet or run 'nmtui' first for GitHub/HTTPS URLs)"
      fi
      echo "  - Local file  : /path/to/key.pub"
      echo "  - Press Enter to skip (local console login only until you add keys)"
      while true; do
        read -r -p "SSH key source [skip]: " INPUT_KEY_SRC
        if [[ -z "$INPUT_KEY_SRC" ]]; then
          break
        fi
        if fetch_ssh_keys "$INPUT_KEY_SRC" "$SSH_KEYS_TMP"; then
          HAS_SSH_KEYS=1
          break
        fi
        echo "Please retry, press Enter to skip, or press Ctrl+C to abort."
      done
    fi

    if [[ $ASSUME_YES -ne 1 ]]; then
      read -r -p "Type YES to erase $EMMC_DEV and install NixOS: " CONFIRM
      if [[ "$CONFIRM" != "YES" ]]; then
        echo "Aborted."
        exit 1
      fi
    fi

    echo "==> Unmounting any active partitions on $EMMC_DEV"
    for part in "''${EMMC_DEV}''${PART_SEP}"*; do
      [[ -b "$part" && "$part" != "$EMMC_DEV" ]] || continue
      umount -f "$part" 2>/dev/null || true
    done

    if [[ $KEEP_PARTITIONS -eq 0 ]]; then
      echo "==> Backing up onboard bootloader (first 4 MiB of $EMMC_DEV)"
      dd if="$EMMC_DEV" of="$BL_BACKUP" bs=1M count=4 status=none
      BL_BYTES=$(stat -c '%s' "$BL_BACKUP")
      if [[ "$BL_BYTES" -ne 4194304 ]]; then
        echo "Error: unexpected bootloader backup size ($BL_BYTES bytes)." >&2
        exit 1
      fi

      echo "==> Writing Phicomm N1 MBR partition table (68M / 512M / 220M layout)"
      parted -s "$EMMC_DEV" mklabel msdos
      parted -s "$EMMC_DEV" mkpart primary fat32 68MiB 580MiB
      parted -s "$EMMC_DEV" mkpart primary btrfs 800MiB 100%

      echo "==> Restoring onboard bootloader without overwriting MBR partition table"
      dd if="$BL_BACKUP" of="$EMMC_DEV" conv=fsync bs=1 count=444 status=none
      dd if="$BL_BACKUP" of="$EMMC_DEV" conv=fsync bs=512 skip=1 seek=1 count=8191 status=none

      partprobe "$EMMC_DEV" || true
      udevadm settle
    fi

    for p in "$PART_BOOT" "$PART_ROOT"; do
      if [[ ! -b "$p" ]]; then
        echo "Error: expected partition $p not found after partitioning." >&2
        exit 1
      fi
    done

    echo "==> Formatting $PART_BOOT (FAT32 BOOT_EMMC) and $PART_ROOT (Btrfs NIXOS_ROOT)"
    wipefs -a "$PART_BOOT" >/dev/null 2>&1 || true
    wipefs -a "$PART_ROOT" >/dev/null 2>&1 || true
    mkfs.vfat -F 32 -n BOOT_EMMC "$PART_BOOT" >/dev/null
    mkfs.btrfs -f -L NIXOS_ROOT "$PART_ROOT" >/dev/null
    udevadm settle

    mount -t btrfs -o compress=zstd,noatime "$PART_ROOT" "$MNT_DIR"
    mkdir -p "$MNT_DIR/boot"
    mount -t vfat "$PART_BOOT" "$MNT_DIR/boot"

    echo "==> Installing Amlogic eMMC autoscript and u-boot.emmc"
    cp "${n1Uboot}/emmc_autoscript" "$MNT_DIR/boot/emmc_autoscript"
    cp "${n1Uboot}/u-boot-n1.bin" "$MNT_DIR/boot/u-boot-n1.bin"
    cp "${n1Uboot}/u-boot.emmc" "$MNT_DIR/boot/u-boot.emmc"

    echo "==> Installing NixOS closure onto eMMC (offline, no compilation)"
    NIX_CONFIG="substituters =" nixos-install \
      --root "$MNT_DIR" \
      --system "$TARGET_SYSTEM" \
      --no-root-passwd \
      --no-channel-copy

    if [[ $HAS_SSH_KEYS -eq 1 ]]; then
      echo "==> Installing /root/.ssh/authorized_keys on eMMC"
      mkdir -p "$MNT_DIR/root/.ssh"
      chmod 700 "$MNT_DIR/root/.ssh"
      cp "$SSH_KEYS_TMP" "$MNT_DIR/root/.ssh/authorized_keys"
      chmod 600 "$MNT_DIR/root/.ssh/authorized_keys"
    fi

    # Preserve saved NetworkManager Wi-Fi connections (e.g. configured via nmtui)
    if [[ -d /etc/NetworkManager/system-connections ]]; then
      shopt -s nullglob
      NM_FILES=(/etc/NetworkManager/system-connections/*)
      shopt -u nullglob
      if [[ ''${#NM_FILES[@]} -gt 0 ]]; then
        echo "==> Migrating saved NetworkManager connection profiles to eMMC"
        mkdir -p "$MNT_DIR/etc/NetworkManager/system-connections"
        chmod 700 "$MNT_DIR/etc/NetworkManager/system-connections"
        cp -a "''${NM_FILES[@]}" "$MNT_DIR/etc/NetworkManager/system-connections/"
        chmod 600 "$MNT_DIR/etc/NetworkManager/system-connections/"*
      fi
    fi

    # Set a local root password on eMMC when running interactively
    if [[ -t 0 && $ASSUME_YES -eq 0 ]]; then
      echo "==> Set root password for the installed eMMC system (for local HDMI/serial login):"
      nixos-enter --root "$MNT_DIR" -c "passwd root" || true
    fi

    echo "==> Verifying installed eMMC layout"
    ls -la "$MNT_DIR/boot"
    df -h "$MNT_DIR" "$MNT_DIR/boot"

    sync
    echo "================================================================"
    echo "Installation complete!"
    if [[ $HAS_SSH_KEYS -eq 0 ]]; then
      echo "NOTE: The default eMMC config disables SSH password login."
      echo "      Add your SSH public key to /root/.ssh/authorized_keys or"
      echo "      deploy your own flake with users.users.root.openssh.authorizedKeys.keys."
    fi
    echo "Next: run 'poweroff', unplug the USB drive, and power on the N1."
    echo "================================================================"
  '';
}
