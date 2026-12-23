{
  lib,
  writeShellApplication,
  btrfs-progs,
  coreutils,
  curl,
  dosfstools,
  e2fsprogs,
  gnugrep,
  gum,
  iproute2,
  openssh,
  parted,
  systemd,
  util-linux,
  n1Uboot,
  emmcSystem ? null,
  emmcExt4System ? null,
}:

writeShellApplication {
  name = "n1-install-emmc";

  runtimeInputs = [
    btrfs-progs
    coreutils
    curl
    dosfstools
    e2fsprogs
    gnugrep
    gum
    iproute2
    openssh
    parted
    systemd
    util-linux
  ];

  meta = {
    description = "Full-screen TUI installer for NixOS (Btrfs or ext4) onto the internal 8GB eMMC of Phicomm N1";
    platforms = lib.platforms.linux;
  };

  text = ''
    set -euo pipefail

    C_ACCENT="''${N1_THEME_ACCENT:-#EE827C}"
    C_ACCENT_SOFT="''${N1_THEME_ACCENT_SOFT:-#F29A94}"
    C_BG="''${N1_THEME_BG:-#1B1B1D}"
    C_SURFACE="''${N1_THEME_SURFACE:-#2C2C30}"
    C_TEXT="''${N1_THEME_TEXT:-#F2F2F4}"
    C_MUTED="''${N1_THEME_MUTED:-#949499}"
    C_INFO="''${N1_THEME_INFO:-#C2A2E8}"
    C_SUCCESS="''${N1_THEME_SUCCESS:-#8BC799}"
    C_WARN="''${N1_THEME_WARN:-#F2C478}"

    DEFAULT_SYSTEM_BTRFS="${if emmcSystem != null then toString emmcSystem else ""}"
    DEFAULT_SYSTEM_EXT4="${if emmcExt4System != null then toString emmcExt4System else ""}"
    EMMC_DEV=""
    CUSTOM_SYSTEM=""
    TARGET_SYSTEM=""
    ROOT_FS="btrfs"
    ROOT_FS_SET=0
    SSH_KEY_URL=""
    ROOT_PASSWORD=""
    ASSUME_YES=0
    KEEP_PARTITIONS=0
    KEEP_PARTITIONS_SET=0
    PLAIN_MODE=0
    IN_ALT_SCREEN=0
    SCREEN_DRAWN=0
    TERM_ROWS=24
    TERM_COLS=80
    BOX_W=76
    PAD_X=2
    TOP_Y=1
    BOX_OUT=""
    FOOTER_OUT=""

    usage() {
      cat <<'EOF'
    Usage:
      n1-install-emmc [options]

    Full-screen TUI installer for NixOS (Btrfs or ext4) onto the internal
    8GB eMMC of Phicomm N1, preserving the onboard Amlogic bootloader.

    Options:
      --device DEV         Target eMMC block device (default: auto-detect MMC device)
      --fs TYPE            Root filesystem: btrfs (default, compress=zstd) or ext4
      --system STORE_PATH  NixOS toplevel store path to install (default: bundled emmc closure)
      --ssh-key-url URL    Fetch SSH authorized keys from an HTTPS URL
      --keep-partitions    Keep existing MBR partition table (only reformat p1/p2)
      --plain              Disable TUI and use plain text prompts
      --yes                Skip interactive prompts and confirmation
      -h, --help           Show this help message

    Theme customization (hex colors):
      N1_THEME_ACCENT (#EE827C)       N1_THEME_ACCENT_SOFT (#F29A94)
      N1_THEME_BG (#1B1B1D)           N1_THEME_SURFACE (#2C2C30)
      N1_THEME_TEXT (#F2F2F4)         N1_THEME_MUTED (#949499)
      N1_THEME_INFO (#C2A2E8)         N1_THEME_SUCCESS (#8BC799)
      N1_THEME_WARN (#F2C478)
    EOF
    }

    while [[ $# -gt 0 ]]; do
      case "$1" in
        --device) EMMC_DEV="$2"; shift 2 ;;
        --fs)
          case "$2" in
            btrfs|ext4) ROOT_FS="$2"; ROOT_FS_SET=1 ;;
            *) echo "Error: --fs must be 'btrfs' or 'ext4' (got: $2)" >&2; usage; exit 1 ;;
          esac
          shift 2
          ;;
        --system) CUSTOM_SYSTEM="$2"; shift 2 ;;
        --ssh-key-url) SSH_KEY_URL="$2"; shift 2 ;;
        --keep-partitions) KEEP_PARTITIONS=1; KEEP_PARTITIONS_SET=1; shift ;;
        --plain) PLAIN_MODE=1; shift ;;
        --yes) ASSUME_YES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Error: unknown argument: $1" >&2; usage; exit 1 ;;
      esac
    done

    USE_TUI=0
    if [[ $PLAIN_MODE -eq 0 && $ASSUME_YES -eq 0 && -t 0 && -t 1 ]]; then
      USE_TUI=1
      export LC_CTYPE="''${LC_CTYPE:-C.UTF-8}"
      export CLICOLOR_FORCE=1
      if [[ "''${TERM:-}" != "linux" && -z "''${COLORTERM:-}" ]]; then
        export COLORTERM=truecolor
      fi
    fi

    ansi_fg() {
      local hex="''${1#\#}" fallback="$2"
      if [[ "''${TERM:-}" == "linux" || ''${#hex} -ne 6 ]]; then
        printf '\033[%sm' "$fallback"
      else
        printf '\033[38;2;%d;%d;%dm' "0x''${hex:0:2}" "0x''${hex:2:2}" "0x''${hex:4:2}"
      fi
    }

    ansi_bg() {
      local hex="''${1#\#}" fallback="$2"
      if [[ "''${TERM:-}" == "linux" || ''${#hex} -ne 6 ]]; then
        printf '\033[%sm' "$fallback"
      else
        printf '\033[48;2;%d;%d;%dm' "0x''${hex:0:2}" "0x''${hex:2:2}" "0x''${hex:4:2}"
      fi
    }

    A_RST=$'\033[0m'
    A_BOLD=$'\033[1m'
    A_ACCENT=$(ansi_fg "$C_ACCENT" "91")
    A_SOFT=$(ansi_fg "$C_ACCENT_SOFT" "91")
    A_BG_FG=$(ansi_fg "$C_BG" "30")
    A_ACCENT_BG=$(ansi_bg "$C_ACCENT" "101")
    A_SURFACE_BG=$(ansi_bg "$C_SURFACE" "40")
    A_TEXT=$(ansi_fg "$C_TEXT" "97")
    A_MUTED=$(ansi_fg "$C_MUTED" "90")
    A_INFO=$(ansi_fg "$C_INFO" "95")
    A_SUCCESS=$(ansi_fg "$C_SUCCESS" "92")
    A_WARN=$(ansi_fg "$C_WARN" "93")

    update_term_size() {
      read -r TERM_ROWS TERM_COLS < <(stty size 2>/dev/null || echo "24 80")
      BOX_W=76
      if [[ $((TERM_COLS - 4)) -lt $BOX_W ]]; then
        BOX_W=$((TERM_COLS - 4))
      fi
      if [[ $BOX_W -lt 54 ]]; then
        BOX_W=54
      fi

      PAD_X=$(( (TERM_COLS - BOX_W) / 2 ))
      if [[ $PAD_X -lt 1 ]]; then
        PAD_X=1
      fi

      TOP_Y=$(( (TERM_ROWS - 26) / 2 ))
      if [[ $TOP_Y -lt 1 ]]; then
        TOP_Y=1
      fi
    }

    enter_alt_screen() {
      if [[ $USE_TUI -eq 1 && $IN_ALT_SCREEN -eq 0 ]]; then
        printf '\033[?1049h\033[2J\033[H'
        IN_ALT_SCREEN=1
        SCREEN_DRAWN=0
      fi
    }

    leave_alt_screen() {
      if [[ $IN_ALT_SCREEN -eq 1 ]]; then
        printf '\033[?1049l'
        IN_ALT_SCREEN=0
        SCREEN_DRAWN=0
      fi
    }

    ui_info() {
      if [[ $USE_TUI -eq 1 ]]; then
        printf '%*s%s%s▸%s %s%s%s\n' "$PAD_X" "" "$A_ACCENT" "$A_BOLD" "$A_RST" "$A_TEXT" "$1" "$A_RST"
      else
        echo "==> $1"
      fi
    }

    ui_ok() {
      if [[ $USE_TUI -eq 1 ]]; then
        printf '%*s%s%s✓%s %s%s%s\n' "$PAD_X" "" "$A_SUCCESS" "$A_BOLD" "$A_RST" "$A_TEXT" "$1" "$A_RST"
      else
        echo "==> OK: $1"
      fi
    }

    ui_warn() {
      if [[ $USE_TUI -eq 1 ]]; then
        printf '%*s%s%s!%s %s%s%s\n' "$PAD_X" "" "$A_WARN" "$A_BOLD" "$A_RST" "$A_WARN" "$1" "$A_RST" >&2
      else
        echo "Warning: $1" >&2
      fi
    }

    ui_err() {
      leave_alt_screen
      if [[ $USE_TUI -eq 1 ]]; then
        printf '%s%s✗%s %s%s%s\n' "$A_ACCENT" "$A_BOLD" "$A_RST" "$A_SOFT" "$1" "$A_RST" >&2
      else
        echo "Error: $1" >&2
      fi
    }

    ui_spin() {
      local title="$1"
      shift
      if [[ $USE_TUI -eq 1 ]]; then
        local rc=0
        gum spin \
          --spinner dot \
          --spinner.foreground "$C_ACCENT" \
          --title.foreground "$C_TEXT" \
          --padding "0 $PAD_X" \
          --title "$title" \
          --show-error \
          -- "$@" || rc=$?
        if [[ -n "$FOOTER_OUT" ]]; then
          printf '\033[s\033[%d;1H%s\033[u' "$TERM_ROWS" "$FOOTER_OUT"
        fi
        return "$rc"
      else
        echo "==> $title"
        "$@"
      fi
    }

    # Render rounded box in pure Bash to avoid multi-process flicker between steps
    build_box() {
      local border_color="$1" pad_v="$2"
      shift 2
      local inner_w=$((BOX_W - 2))
      local content_w=$((inner_w - 6))
      local margin="" hbar="" blank_inner="" out="" tmp=""
      printf -v margin '%*s' "$PAD_X" ""
      printf -v hbar '%*s' "$inner_w" ""
      hbar="''${hbar// /─}"
      printf -v blank_inner '%*s' "$inner_w" ""

      printf -v tmp '%s%s╭%s╮%s\033[K\n' "$margin" "$border_color" "$hbar" "$A_RST"
      out+="$tmp"
      if [[ $pad_v -eq 1 ]]; then
        printf -v tmp '%s%s│%s%s%s│%s\033[K\n' "$margin" "$border_color" "$A_RST" "$blank_inner" "$border_color" "$A_RST"
        out+="$tmp"
      fi

      local line plain vis_len rpad sp
      for line in "$@"; do
        plain="$line"
        while [[ "$plain" =~ $'\033'\[[0-9\;]*m ]]; do
          plain="''${plain//"''${BASH_REMATCH[0]}"/}"
        done
        vis_len=''${#plain}
        rpad=$((content_w - vis_len))
        [[ $rpad -lt 0 ]] && rpad=0
        printf -v sp '%*s' "$rpad" ""
        printf -v tmp '%s%s│%s   %s%s%s   %s│%s\033[K\n' \
          "$margin" "$border_color" "$A_RST" "$line" "$A_RST" "$sp" "$border_color" "$A_RST"
        out+="$tmp"
      done

      if [[ $pad_v -eq 1 ]]; then
        printf -v tmp '%s%s│%s%s%s│%s\033[K\n' "$margin" "$border_color" "$A_RST" "$blank_inner" "$border_color" "$A_RST"
        out+="$tmp"
      fi
      printf -v tmp '%s%s╰%s╯%s\033[K' "$margin" "$border_color" "$hbar" "$A_RST"
      BOX_OUT="''${out}''${tmp}"
    }

    build_footer() {
      local hint="$1"
      local vis_len=''${#hint}
      local lpad=$(( (TERM_COLS - vis_len) / 2 ))
      [[ $lpad -lt 0 ]] && lpad=0
      local rpad=$(( TERM_COLS - vis_len - lpad ))
      [[ $rpad -lt 0 ]] && rpad=0
      local lsp="" rsp=""
      printf -v lsp '%*s' "$lpad" ""
      printf -v rsp '%*s' "$rpad" ""
      printf -v FOOTER_OUT '%s%s%s%s%s%s' "$A_SURFACE_BG" "$A_MUTED" "$lsp" "$hint" "$rsp" "$A_RST"
    }

    render_screen() {
      local active_step="$1"
      local footer_hint="''${2:-↑/↓ Navigate · Enter Select · Ctrl+C Abort}"
      [[ $USE_TUI -eq 1 ]] || return 0

      local prev_rows=$TERM_ROWS prev_cols=$TERM_COLS
      update_term_size
      local clear_seq=""
      if [[ $SCREEN_DRAWN -eq 0 || $TERM_ROWS -ne $prev_rows || $TERM_COLS -ne $prev_cols ]]; then
        clear_seq=$'\033[2J'
      else
        # Clear rows above TOP_Y in case a taller previous step scrolled the screen
        local r
        for ((r = 1; r < TOP_Y; r++)); do
          clear_seq+=$'\033['"''${r}"$';1H\033[K'
        done
      fi

      local net_ansi="$A_WARN"
      [[ "$NET_STATUS" == "online" ]] && net_ansi="$A_SUCCESS"

      local steps_bar="" sep="''${A_MUTED} · ''${A_RST}"
      local labels=("Partition" "SSH Keys" "Password" "Confirm" "Install")
      local i idx label
      for i in "''${!labels[@]}"; do
        idx=$((i + 1))
        label="''${labels[$i]}"
        [[ $i -gt 0 ]] && steps_bar+="$sep"
        if [[ $idx -lt $active_step ]]; then
          steps_bar+="''${A_SUCCESS}✓ ''${label}''${A_RST}"
        elif [[ $idx -eq $active_step ]]; then
          steps_bar+="''${A_ACCENT_BG}''${A_BG_FG}''${A_BOLD} ''${idx}. ''${label} ''${A_RST}"
        else
          steps_bar+="''${A_MUTED}''${idx}. ''${label}''${A_RST}"
        fi
      done

      local fs_subtitle fs_label fs_opt
      if [[ "$ROOT_FS" == "ext4" ]]; then
        fs_subtitle="ext4 (noatime)"
        fs_label="Root (ext4)"
        fs_opt="noatime"
      else
        fs_subtitle="Btrfs (zstd)"
        fs_label="Root (Btrfs)"
        fs_opt="zstd   "
      fi

      local r_dev r_boot r_root r_net
      printf -v r_dev '%s%-14s%s  %s%s%s%s' "$A_INFO" "Target eMMC" "$A_RST" "$A_TEXT" "$A_BOLD" "$EMMC_DEV ($EMMC_SIZE)" "$A_RST"
      printf -v r_boot '%s%-14s%s  %s%s  ·  512 MiB  ·  BOOT_EMMC%s' "$A_INFO" "Boot (FAT32)" "$A_RST" "$A_TEXT" "$PART_BOOT" "$A_RST"
      printf -v r_root '%s%-14s%s  %s%s  ·  %s  ·  NIXOS_ROOT%s' "$A_INFO" "$fs_label" "$A_RST" "$A_TEXT" "$PART_ROOT" "$fs_opt" "$A_RST"
      printf -v r_net '%s%-14s%s  %s%s%s%s' "$A_INFO" "Network" "$A_RST" "$net_ansi" "$A_BOLD" "$NET_STATUS" "$A_RST"

      build_box "$A_ACCENT" 1 \
        "''${A_ACCENT}''${A_BOLD}NixOS · Phicomm N1 eMMC Installer''${A_RST}" \
        "''${A_MUTED}Amlogic S905D · ''${fs_subtitle} · Offline Closure''${A_RST}" \
        "" \
        "$r_dev" \
        "$r_boot" \
        "$r_root" \
        "$r_net" \
        "" \
        "$steps_bar"

      build_footer "$footer_hint"

      # Atomic synchronized update: overwrite card in-place, clear only below card, paint footer
      printf '\033[?2026h%s\033[%d;1H%s\n\033[J\n\033[s\033[%d;1H%s\033[u\033[?2026l' \
        "$clear_seq" "$TOP_Y" "$BOX_OUT" "$TERM_ROWS" "$FOOTER_OUT"
      SCREEN_DRAWN=1
    }

    detect_closure_fs() {
      local sys_path="$1"
      local fstab="$sys_path/etc/fstab"
      [[ -r "$fstab" ]] || return 1
      local dev mp fstype _rest
      while read -r dev mp fstype _rest; do
        [[ -z "$dev" || "$dev" == \#* ]] && continue
        if [[ "$mp" == "/" ]]; then
          case "$fstype" in
            btrfs|ext4)
              echo "$fstype"
              return 0
              ;;
          esac
          return 1
        fi
      done < "$fstab"
      return 1
    }

    resolve_target_system() {
      if [[ -n "$CUSTOM_SYSTEM" ]]; then
        TARGET_SYSTEM="$CUSTOM_SYSTEM"
      elif [[ "$ROOT_FS" == "ext4" ]]; then
        TARGET_SYSTEM="$DEFAULT_SYSTEM_EXT4"
      else
        TARGET_SYSTEM="$DEFAULT_SYSTEM_BTRFS"
      fi
    }

    if [[ $EUID -ne 0 ]]; then
      ui_err "n1-install-emmc must be run as root."
      exit 1
    fi

    if [[ -n "$CUSTOM_SYSTEM" && $ROOT_FS_SET -eq 0 ]]; then
      DETECTED_FS=$(detect_closure_fs "$CUSTOM_SYSTEM" || true)
      if [[ -n "$DETECTED_FS" ]]; then
        ROOT_FS="$DETECTED_FS"
      fi
    elif [[ -z "$CUSTOM_SYSTEM" && $ROOT_FS_SET -eq 0 && -z "$DEFAULT_SYSTEM_BTRFS" && -n "$DEFAULT_SYSTEM_EXT4" ]]; then
      ROOT_FS="ext4"
    fi

    CAN_CHOOSE_FS=0
    if [[ -z "$CUSTOM_SYSTEM" && $ROOT_FS_SET -eq 0 && -n "$DEFAULT_SYSTEM_BTRFS" && -n "$DEFAULT_SYSTEM_EXT4" ]]; then
      CAN_CHOOSE_FS=1
    fi

    resolve_target_system

    if [[ -z "$TARGET_SYSTEM" || ! -d "$TARGET_SYSTEM" ]]; then
      ui_err "target NixOS system closure not found for '$ROOT_FS': ''${TARGET_SYSTEM:-<unset>}"
      echo "Pass --system /nix/store/...-nixos-system-... or use the bundled usbImage." >&2
      exit 1
    fi

    # Wait for first-boot sd-image Nix DB registration before checking closure validity
    if [[ "$(systemctl is-active register-nix-paths.service 2>/dev/null || true)" == "activating" ]]; then
      # shellcheck disable=SC2016
      ui_spin "Waiting for first-boot Nix store registration..." bash -c '
        while [[ "$(systemctl is-active register-nix-paths.service 2>/dev/null || true)" == "activating" ]]; do
          sleep 1
        done
      '
    fi

    if ! nix-store --check-validity "$TARGET_SYSTEM" >/dev/null 2>&1; then
      ui_err "$TARGET_SYSTEM is not registered as a valid store path in the local Nix DB."
      echo "Wait for boot initialization to complete or import the closure with nix-store --import." >&2
      exit 1
    fi

    if [[ $CAN_CHOOSE_FS -eq 1 ]]; then
      if [[ ! -d "$DEFAULT_SYSTEM_EXT4" ]] || ! nix-store --check-validity "$DEFAULT_SYSTEM_EXT4" >/dev/null 2>&1; then
        CAN_CHOOSE_FS=0
      fi
    fi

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
      ui_err "could not locate internal eMMC block device. Pass --device /dev/mmcblkX."
      lsblk -d -o NAME,SIZE,TYPE,TRAN >&2 || true
      exit 1
    fi

    ROOT_SRC=$(findmnt -no SOURCE / || true)
    if [[ "$ROOT_SRC" == "$EMMC_DEV"* ]]; then
      ui_err "currently booted from $EMMC_DEV ($ROOT_SRC)."
      echo "Boot from the NixOS USB drive before running n1-install-emmc." >&2
      exit 1
    fi

    has_network() {
      [[ -n "$(ip route show default 2>/dev/null || true)" || -n "$(ip -6 route show default 2>/dev/null || true)" ]]
    }

    fetch_ssh_keys_url() {
      local url="$1"
      local out_file="$2"
      local raw_file

      if [[ "$url" != https://* ]]; then
        ui_warn "URL must start with https://"
        return 1
      fi
      if ! has_network; then
        ui_warn "No default network route detected. Connect Ethernet or run 'nmtui' first."
        return 1
      fi

      raw_file=$(mktemp /tmp/n1-ssh-keys-raw.XXXXXX)
      if ! ui_spin "Fetching SSH keys from $url..." curl -fsSL --connect-timeout 10 --max-time 20 "$url" -o "$raw_file"; then
        rm -f "$raw_file"
        ui_warn "Failed to download keys from $url"
        return 1
      fi

      # Filter out non-key lines (e.g. HTML error responses)
      grep -E '^(ssh-(ed25519|rsa|dss)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh-ed25519|ecdsa-sha2-nistp256)@openssh\.com) ' "$raw_file" > "$out_file" || true
      rm -f "$raw_file"

      if [[ ! -s "$out_file" ]]; then
        ui_warn "No valid SSH public keys found at $url"
        return 1
      fi

      SSH_KEY_FP=$(ssh-keygen -lf "$out_file" 2>/dev/null || true)
      return 0
    }

    case "$EMMC_DEV" in
      *mmcblk*|*nvme*|*loop*) PART_SEP="p" ;;
      *) PART_SEP="" ;;
    esac
    PART_BOOT="''${EMMC_DEV}''${PART_SEP}1"
    PART_ROOT="''${EMMC_DEV}''${PART_SEP}2"
    EMMC_SIZE=$(lsblk -dn -o SIZE "$EMMC_DEV" | tr -d '[:space:]')
    SSH_KEY_FP=""

    NET_STATUS="offline"
    if has_network; then
      NET_STATUS="online"
    fi

    MNT_DIR=$(mktemp -d /tmp/n1-emmc-mnt.XXXXXX)
    BL_BACKUP=$(mktemp /tmp/n1-emmc-bootloader.XXXXXX.bin)
    SSH_KEYS_TMP=$(mktemp /tmp/n1-ssh-keys.XXXXXX)

    cleanup() {
      leave_alt_screen
      umount -R "$MNT_DIR" 2>/dev/null || true
      rmdir "$MNT_DIR" 2>/dev/null || true
      rm -f "$BL_BACKUP" "$SSH_KEYS_TMP"
    }
    trap cleanup EXIT

    if [[ $USE_TUI -eq 1 ]]; then
      enter_alt_screen
    else
      if [[ $CAN_CHOOSE_FS -eq 1 && -t 0 && $ASSUME_YES -eq 0 ]]; then
        while true; do
          read -r -p "Root filesystem [btrfs/ext4] (default: btrfs): " INPUT_FS
          case "''${INPUT_FS:-btrfs}" in
            btrfs|ext4)
              ROOT_FS="''${INPUT_FS:-btrfs}"
              resolve_target_system
              break
              ;;
            *) echo "Please enter 'btrfs' or 'ext4'." ;;
          esac
        done
      fi
      ROOT_FS_DESC="Btrfs compress=zstd"
      [[ "$ROOT_FS" == "ext4" ]] && ROOT_FS_DESC="ext4 noatime"
      echo "================================================================"
      echo "Phicomm N1 -> Internal eMMC NixOS Installer"
      echo "================================================================"
      echo "Target device : $EMMC_DEV ($EMMC_SIZE)"
      echo "System closure: $TARGET_SYSTEM"
      echo "Boot partition: $PART_BOOT (FAT32, 512 MiB, LABEL=BOOT_EMMC)"
      echo "Root partition: $PART_ROOT ($ROOT_FS_DESC, LABEL=NIXOS_ROOT)"
      echo "Network       : $NET_STATUS"
      echo "WARNING: ALL DATA ON $EMMC_DEV WILL BE ERASED!"
      echo "================================================================"
    fi

    # Step 1: Partition strategy & root filesystem
    if [[ $USE_TUI -eq 1 ]]; then
      if [[ $KEEP_PARTITIONS_SET -eq 0 ]]; then
        render_screen 1
        PART_CHOICE=$(gum choose \
          --padding "0 $PAD_X" \
          --header "Partitioning strategy:" \
          --header.foreground "$C_ACCENT_SOFT" \
          --cursor "▸ " \
          --cursor.foreground "$C_ACCENT" \
          --selected.foreground "$C_ACCENT" \
          "Create fresh partition table (recommended, bootloader preserved)" \
          "Keep existing partition table (reformat boot & root only)")
        if [[ "$PART_CHOICE" == Keep* ]]; then
          KEEP_PARTITIONS=1
        fi
      fi

      if [[ $CAN_CHOOSE_FS -eq 1 ]]; then
        render_screen 1
        FS_CHOICE=$(gum choose \
          --padding "0 $PAD_X" \
          --header "Root filesystem:" \
          --header.foreground "$C_ACCENT_SOFT" \
          --cursor "▸ " \
          --cursor.foreground "$C_ACCENT" \
          --selected.foreground "$C_ACCENT" \
          "Btrfs (compress=zstd, recommended for 8 GB eMMC)" \
          "ext4 (noatime, classic & SQLite/Docker friendly)")
        if [[ "$FS_CHOICE" == ext4* ]]; then
          ROOT_FS="ext4"
        else
          ROOT_FS="btrfs"
        fi
        resolve_target_system
      fi
    fi

    # Step 2: SSH public keys (Skip or HTTPS URL)
    HAS_SSH_KEYS=0
    if [[ -n "$SSH_KEY_URL" ]]; then
      [[ $USE_TUI -eq 1 ]] && render_screen 2 "Fetching SSH keys..."
      if fetch_ssh_keys_url "$SSH_KEY_URL" "$SSH_KEYS_TMP"; then
        HAS_SSH_KEYS=1
      else
        ui_err "could not load SSH keys from $SSH_KEY_URL."
        exit 1
      fi
    elif [[ -s /root/.ssh/authorized_keys ]]; then
      cp /root/.ssh/authorized_keys "$SSH_KEYS_TMP"
      SSH_KEY_FP=$(ssh-keygen -lf "$SSH_KEYS_TMP" 2>/dev/null || true)
      HAS_SSH_KEYS=1
    elif [[ $USE_TUI -eq 1 ]]; then
      while true; do
        render_screen 2
        KEY_MODE=$(gum choose \
          --padding "0 $PAD_X" \
          --header "SSH public key for root (default eMMC disables SSH password login):" \
          --header.foreground "$C_ACCENT_SOFT" \
          --cursor "▸ " \
          --cursor.foreground "$C_ACCENT" \
          --selected.foreground "$C_ACCENT" \
          "Skip" \
          "Enter HTTPS URL (e.g. https://github.com/<user>.keys)")

        if [[ "$KEY_MODE" == Skip* ]]; then
          break
        fi

        KEY_URL=$(gum input \
          --padding "0 $PAD_X" \
          --width "$BOX_W" \
          --header "HTTPS URL to authorized_keys / .pub file:" \
          --header.foreground "$C_MUTED" \
          --prompt "▸ " \
          --prompt.foreground "$C_ACCENT" \
          --cursor.foreground "$C_ACCENT" \
          --placeholder "https://github.com/username.keys" || true)
        if [[ -n "$KEY_URL" ]] && fetch_ssh_keys_url "$KEY_URL" "$SSH_KEYS_TMP"; then
          HAS_SSH_KEYS=1
          break
        fi
        sleep 1.5
      done
    elif [[ -t 0 && $ASSUME_YES -eq 0 ]]; then
      echo ""
      echo "SSH public key URL for root (default eMMC disables SSH password login):"
      echo "  e.g. https://github.com/<user>.keys — press Enter to skip"
      while true; do
        read -r -p "HTTPS URL [skip]: " INPUT_KEY_URL
        if [[ -z "$INPUT_KEY_URL" ]]; then
          break
        fi
        if fetch_ssh_keys_url "$INPUT_KEY_URL" "$SSH_KEYS_TMP"; then
          HAS_SSH_KEYS=1
          echo "==> Verified SSH key fingerprints:"
          echo "$SSH_KEY_FP"
          break
        fi
        echo "Please retry, press Enter to skip, or press Ctrl+C to abort."
      done
    fi

    # Step 3: Local root password
    if [[ $USE_TUI -eq 1 ]]; then
      while true; do
        render_screen 3 "Type password or press Enter to skip · Ctrl+C Abort"
        PW1=$(gum input \
          --password \
          --padding "0 $PAD_X" \
          --width "$BOX_W" \
          --header "Set root password for local HDMI/serial login (leave empty to skip):" \
          --header.foreground "$C_ACCENT_SOFT" \
          --prompt "▸ " \
          --prompt.foreground "$C_ACCENT" \
          --cursor.foreground "$C_ACCENT" \
          --placeholder "Enter password (optional)" || true)
        if [[ -z "$PW1" ]]; then
          break
        fi
        PW2=$(gum input \
          --password \
          --padding "0 $PAD_X" \
          --width "$BOX_W" \
          --header "Confirm root password:" \
          --header.foreground "$C_MUTED" \
          --prompt "▸ " \
          --prompt.foreground "$C_ACCENT" \
          --cursor.foreground "$C_ACCENT" \
          --placeholder "Retype password" || true)
        if [[ "$PW1" == "$PW2" ]]; then
          ROOT_PASSWORD="$PW1"
          break
        fi
        ui_warn "Passwords do not match. Please try again."
        sleep 1.2
      done
    fi

    # Step 4: Final confirmation
    if [[ $ASSUME_YES -ne 1 ]]; then
      if [[ $USE_TUI -eq 1 ]]; then
        render_screen 4 "←/→ Choose · Enter Confirm · Ctrl+C Abort"
        KEY_COUNT=0
        if [[ $HAS_SSH_KEYS -eq 1 ]]; then
          KEY_COUNT=$(wc -l < "$SSH_KEYS_TMP")
          FP_LINES=()
          FP_MAX_W=$((BOX_W - 8))
          while IFS= read -r fp_line; do
            [[ -n "$fp_line" ]] || continue
            if [[ ''${#fp_line} -gt $FP_MAX_W ]]; then
              fp_line="''${fp_line:0:$((FP_MAX_W - 3))}..."
            fi
            FP_LINES+=("''${A_TEXT}''${fp_line}''${A_RST}")
          done <<< "$SSH_KEY_FP"
          build_box "$A_SUCCESS" 0 \
            "''${A_SUCCESS}''${A_BOLD}Verified SSH Keys ($KEY_COUNT)''${A_RST}" \
            "''${FP_LINES[@]}"
          printf '%s\n\n' "$BOX_OUT"
        fi
        PW_STATUS="skipped"
        [[ -n "$ROOT_PASSWORD" ]] && PW_STATUS="set"
        PART_SUMMARY="fresh"
        [[ $KEEP_PARTITIONS -eq 1 ]] && PART_SUMMARY="keep"
        build_box "$A_WARN" 0 \
          "''${A_WARN}''${A_BOLD}WARNING: ALL DATA ON $EMMC_DEV ($EMMC_SIZE) WILL BE ERASED''${A_RST}" \
          "''${A_MUTED}Partitions: $PART_SUMMARY · FS: $ROOT_FS · SSH keys: $KEY_COUNT · Password: $PW_STATUS''${A_RST}"
        printf '%s\n\n' "$BOX_OUT"
        if ! gum confirm \
          --default=false \
          --padding "0 $PAD_X" \
          --affirmative "Erase & Install" \
          --negative "Cancel" \
          --prompt.foreground "$C_ACCENT_SOFT" \
          --selected.background "$C_ACCENT" \
          --selected.foreground "$C_BG" \
          --unselected.background "$C_SURFACE" \
          --unselected.foreground "$C_TEXT" \
          "Proceed with writing NixOS to $EMMC_DEV?"; then
          leave_alt_screen
          ui_warn "Installation cancelled."
          exit 1
        fi
      else
        read -r -p "Type YES to erase $EMMC_DEV and install NixOS: " CONFIRM
        if [[ "$CONFIRM" != "YES" ]]; then
          echo "Aborted."
          exit 1
        fi
      fi
    fi

    # Step 5: Install
    [[ $USE_TUI -eq 1 ]] && render_screen 5 "Installing NixOS onto $EMMC_DEV — do not power off..."

    ui_info "Unmounting active partitions on $EMMC_DEV"
    for part in "''${EMMC_DEV}''${PART_SEP}"*; do
      [[ -b "$part" && "$part" != "$EMMC_DEV" ]] || continue
      umount -f "$part" 2>/dev/null || true
    done

    if [[ $KEEP_PARTITIONS -eq 0 ]]; then
      ui_spin "Backing up onboard bootloader (first 4 MiB)..." \
        dd if="$EMMC_DEV" of="$BL_BACKUP" bs=1M count=4 status=none

      BL_BYTES=$(stat -c '%s' "$BL_BACKUP")
      if [[ "$BL_BYTES" -ne 4194304 ]]; then
        ui_err "unexpected bootloader backup size ($BL_BYTES bytes)."
        exit 1
      fi

      ROOT_FS_LABEL="Btrfs"
      [[ "$ROOT_FS" == "ext4" ]] && ROOT_FS_LABEL="ext4"

      # Boot partition: start at 68 MiB (139264s), length 512 MiB + 32 KiB (1048640 sectors -> end 1187903s)
      # so FAT32 metadata (~1040 KiB) leaves >511 MiB usable: both df -Th and lsblk report 512M.
      # shellcheck disable=SC2016
      ui_spin "Writing MBR partition table (512 MiB boot + $ROOT_FS_LABEL root)..." bash -c '
        set -euo pipefail
        parted -s "$1" mklabel msdos
        parted -s -a minimal "$1" mkpart primary fat32 139264s 1187903s
        parted -s "$1" mkpart primary "$2" 800MiB 100%
      ' _ "$EMMC_DEV" "$ROOT_FS"

      # Restore bootloader bytes 0..444 and sectors 1..8191, preserving MBR bytes 446..511
      # shellcheck disable=SC2016
      ui_spin "Restoring onboard bootloader..." bash -c '
        set -euo pipefail
        dd if="$1" of="$2" conv=fsync bs=1 count=444 status=none
        dd if="$1" of="$2" conv=fsync bs=512 skip=1 seek=1 count=8191 status=none
        partprobe "$2" || true
        udevadm settle
      ' _ "$BL_BACKUP" "$EMMC_DEV"
    fi

    for p in "$PART_BOOT" "$PART_ROOT"; do
      if [[ ! -b "$p" ]]; then
        ui_err "expected partition $p not found after partitioning."
        exit 1
      fi
    done

    if [[ "$ROOT_FS" == "ext4" ]]; then
      # shellcheck disable=SC2016
      ui_spin "Formatting $PART_BOOT (FAT32) and $PART_ROOT (ext4)..." bash -c '
        set -euo pipefail
        wipefs -a "$1" >/dev/null 2>&1 || true
        wipefs -a "$2" >/dev/null 2>&1 || true
        mkfs.vfat -F 32 -n BOOT_EMMC "$1" >/dev/null
        mkfs.ext4 -F -L NIXOS_ROOT "$2" >/dev/null
        udevadm settle
      ' _ "$PART_BOOT" "$PART_ROOT"

      mount -t ext4 -o noatime "$PART_ROOT" "$MNT_DIR"
    else
      # shellcheck disable=SC2016
      ui_spin "Formatting $PART_BOOT (FAT32) and $PART_ROOT (Btrfs zstd)..." bash -c '
        set -euo pipefail
        wipefs -a "$1" >/dev/null 2>&1 || true
        wipefs -a "$2" >/dev/null 2>&1 || true
        mkfs.vfat -F 32 -n BOOT_EMMC "$1" >/dev/null
        mkfs.btrfs -f -L NIXOS_ROOT "$2" >/dev/null
        udevadm settle
      ' _ "$PART_BOOT" "$PART_ROOT"

      mount -t btrfs -o compress=zstd,noatime "$PART_ROOT" "$MNT_DIR"
    fi
    mkdir -p "$MNT_DIR/boot"
    mount -t vfat "$PART_BOOT" "$MNT_DIR/boot"

    # shellcheck disable=SC2016
    ui_spin "Installing eMMC autoscript and u-boot.emmc..." bash -c '
      set -euo pipefail
      cp "$1/emmc_autoscript" "$2/boot/emmc_autoscript"
      cp "$1/u-boot-n1.bin" "$2/boot/u-boot-n1.bin"
      cp "$1/u-boot.emmc" "$2/boot/u-boot.emmc"
    ' _ "${n1Uboot}" "$MNT_DIR"

    ui_spin "Installing NixOS closure onto eMMC (offline)..." \
      env NIX_CONFIG="substituters =" nixos-install \
        --root "$MNT_DIR" \
        --system "$TARGET_SYSTEM" \
        --no-root-passwd \
        --no-channel-copy

    if [[ $HAS_SSH_KEYS -eq 1 ]]; then
      mkdir -p "$MNT_DIR/root/.ssh"
      chmod 700 "$MNT_DIR/root/.ssh"
      cp "$SSH_KEYS_TMP" "$MNT_DIR/root/.ssh/authorized_keys"
      chmod 600 "$MNT_DIR/root/.ssh/authorized_keys"
      ui_ok "Installed /root/.ssh/authorized_keys"
    fi

    if [[ -d /etc/NetworkManager/system-connections ]]; then
      shopt -s nullglob
      NM_FILES=(/etc/NetworkManager/system-connections/*)
      shopt -u nullglob
      if [[ ''${#NM_FILES[@]} -gt 0 ]]; then
        mkdir -p "$MNT_DIR/etc/NetworkManager/system-connections"
        chmod 700 "$MNT_DIR/etc/NetworkManager/system-connections"
        cp -a "''${NM_FILES[@]}" "$MNT_DIR/etc/NetworkManager/system-connections/"
        chmod 600 "$MNT_DIR/etc/NetworkManager/system-connections/"*
        ui_ok "Migrated saved NetworkManager profiles"
      fi
    fi

    if [[ -n "$ROOT_PASSWORD" ]]; then
      printf 'root:%s\n' "$ROOT_PASSWORD" | nixos-enter --root "$MNT_DIR" -c "chpasswd"
      unset ROOT_PASSWORD
      ui_ok "Configured root password"
    elif [[ $USE_TUI -eq 0 && -t 0 && $ASSUME_YES -eq 0 ]]; then
      echo ""
      ui_info "Set root password for local HDMI/serial login:"
      nixos-enter --root "$MNT_DIR" -c "passwd root" || true
    fi

    DISK_SUMMARY=$(df -Th "$MNT_DIR" "$MNT_DIR/boot")
    ui_spin "Flushing buffers (sync)..." sync

    leave_alt_screen

    if [[ $USE_TUI -eq 1 ]]; then
      update_term_size
      echo ""
      DONE_LINES=(
        "$(gum style --foreground "$C_SUCCESS" --bold "✓ Installation Complete")"
        ""
        "$(gum style --foreground "$C_TEXT" "$DISK_SUMMARY")"
        ""
        "$(gum style --foreground "$C_ACCENT_SOFT" "Next: run 'poweroff', unplug the USB drive, and power on the N1.")"
      )
      if [[ "$ROOT_FS" == "ext4" && -z "$CUSTOM_SYSTEM" ]]; then
        DONE_LINES+=("$(gum style --foreground "$C_INFO" "Tip: use '.#emmc-ext4' for future nixos-rebuild updates.")")
      fi
      if [[ $HAS_SSH_KEYS -eq 0 ]]; then
        DONE_LINES+=("$(gum style --foreground "$C_WARN" "Note: eMMC disables SSH password login — add SSH keys after local login.")")
      fi
      gum style \
        --border rounded \
        --border-foreground "$C_SUCCESS" \
        --width "$BOX_W" \
        --padding "1 3" \
        --margin "0 $PAD_X" \
        "''${DONE_LINES[@]}"
      echo ""
    else
      echo "==> Verifying installed eMMC layout"
      echo "$DISK_SUMMARY"
      echo "================================================================"
      echo "Installation complete!"
      if [[ "$ROOT_FS" == "ext4" && -z "$CUSTOM_SYSTEM" ]]; then
        echo "TIP: Use '.#emmc-ext4' (or ext4 fileSystems.\"/\") for future nixos-rebuild updates."
      fi
      if [[ $HAS_SSH_KEYS -eq 0 ]]; then
        echo "NOTE: The default eMMC config disables SSH password login."
        echo "      Add your SSH public key to /root/.ssh/authorized_keys or"
        echo "      deploy your own flake with users.users.root.openssh.authorizedKeys.keys."
      fi
      echo "Next: run 'poweroff', unplug the USB drive, and power on the N1."
      echo "================================================================"
    fi
  '';
}
