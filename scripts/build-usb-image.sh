#!/usr/bin/env bash
set -euo pipefail

# Build a bootable NixOS USB image for Phicomm N1 on an aarch64-linux NixOS host
# (e.g. a NixOS VM in OrbStack on Apple Silicon macOS).
#
# Extracts Amlogic autoscripts and u-boot-n1.bin (installed as u-boot.ext) from
# an ophub s905d Armbian image, then installs a NixOS flake configuration onto
# a loopback image ready to flash with dd.

usage() {
  cat <<'EOF'
Usage:
  ./scripts/build-usb-image.sh \
    --armbian-img /path/to/Armbian_amlogic_s905d.img \
    --out /path/to/nixos-n1-usb.img \
    [--flake .#usb-test] \
    [--size 2304M] \
    [--ssh-key ~/.ssh/id_ed25519.pub]

Options:
  --armbian-img PATH   Uncompressed ophub s905d Armbian .img (source of u-boot-n1.bin and autoscripts)
  --out PATH           Output raw image path
  --flake REF          NixOS configuration flake ref (default: .#usb-test)
  --size SIZE          Total image size passed to truncate (default: 2304M)
  --ssh-key PATH       Optional SSH public key file injected into /root/.ssh/authorized_keys
EOF
}

ARMBIAN_IMG=""
OUT_IMG=""
FLAKE_REF=".#usb-test"
IMG_SIZE="2304M"
SSH_KEY_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --armbian-img) ARMBIAN_IMG="$2"; shift 2 ;;
    --out) OUT_IMG="$2"; shift 2 ;;
    --flake) FLAKE_REF="$2"; shift 2 ;;
    --size) IMG_SIZE="$2"; shift 2 ;;
    --ssh-key) SSH_KEY_FILE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$ARMBIAN_IMG" || -z "$OUT_IMG" ]]; then
  usage
  exit 1
fi

if [[ "$(uname -s)" != "Linux" || "$(uname -m)" != "aarch64" ]]; then
  echo "Error: this script must run on an aarch64-linux NixOS host (e.g. inside OrbStack NixOS VM)." >&2
  exit 1
fi

if ! command -v nixos-install >/dev/null 2>&1; then
  echo "Error: nixos-install not found in PATH." >&2
  exit 1
fi

if [[ ! -f "$ARMBIAN_IMG" ]]; then
  echo "Error: Armbian image not found: $ARMBIAN_IMG" >&2
  exit 1
fi

if [[ -n "$SSH_KEY_FILE" && ! -f "$SSH_KEY_FILE" ]]; then
  echo "Error: SSH public key file not found: $SSH_KEY_FILE" >&2
  exit 1
fi

FLAKE_PATH="${FLAKE_REF%%#*}"
CONFIG_NAME="${FLAKE_REF#*#}"
NIX_FLAGS=(--extra-experimental-features "nix-command flakes")

echo "==> Building NixOS configuration: ${FLAKE_PATH}#nixosConfigurations.${CONFIG_NAME}"
TOPLEVEL=$(nix "${NIX_FLAGS[@]}" \
  build "${FLAKE_PATH}#nixosConfigurations.${CONFIG_NAME}.config.system.build.toplevel" \
  --no-link --print-out-paths)
echo "    Toplevel: $TOPLEVEL"

echo "==> Creating ${IMG_SIZE} raw image: ${OUT_IMG}"
rm -f "$OUT_IMG"
truncate -s "$IMG_SIZE" "$OUT_IMG"

nix "${NIX_FLAGS[@]}" shell --inputs-from "$FLAKE_PATH" nixpkgs#parted -c bash -c '
  parted -s "$1" mklabel msdos
  parted -s "$1" mkpart primary fat32 4MiB 388MiB
  parted -s "$1" set 1 boot on
  parted -s "$1" mkpart primary ext4 388MiB 100%
' _ "$OUT_IMG"

LOOP_OUT=""
LOOP_ARM=""
MNT_DIR=""
ARM_BOOT_DIR=""

cleanup() {
  [[ -n "$MNT_DIR" ]] && sudo umount -R "$MNT_DIR" 2>/dev/null || true
  [[ -n "$ARM_BOOT_DIR" ]] && sudo umount "$ARM_BOOT_DIR" 2>/dev/null || true
  [[ -n "$LOOP_OUT" ]] && sudo losetup -d "$LOOP_OUT" 2>/dev/null || true
  [[ -n "$LOOP_ARM" ]] && sudo losetup -d "$LOOP_ARM" 2>/dev/null || true
  [[ -n "$MNT_DIR" ]] && rmdir "$MNT_DIR" 2>/dev/null || true
  [[ -n "$ARM_BOOT_DIR" ]] && rmdir "$ARM_BOOT_DIR" 2>/dev/null || true
}
trap cleanup EXIT

LOOP_OUT=$(sudo losetup -fP --show "$OUT_IMG")
LOOP_ARM=$(sudo losetup -fPr --show "$ARMBIAN_IMG")
MNT_DIR=$(mktemp -d /tmp/n1-mnt.XXXXXX)
ARM_BOOT_DIR=$(mktemp -d /tmp/n1-arm-boot.XXXXXX)

echo "==> Formatting BOOT (FAT32) and NIXOS_USB (ext4)"
nix "${NIX_FLAGS[@]}" shell --inputs-from "$FLAKE_PATH" nixpkgs#dosfstools nixpkgs#e2fsprogs -c bash -c '
  sudo "$(command -v mkfs.vfat)" -F 32 -n BOOT "$1"
  sudo "$(command -v mkfs.ext4)" -F -i 8192 -L NIXOS_USB "$2"
' _ "${LOOP_OUT}p1" "${LOOP_OUT}p2"

sudo mount "${LOOP_OUT}p2" "$MNT_DIR"
sudo mkdir -p "$MNT_DIR/boot"
sudo mount "${LOOP_OUT}p1" "$MNT_DIR/boot"

echo "==> Copying Amlogic autoscripts and mainline U-Boot (u-boot.ext)"
sudo mount -o ro "${LOOP_ARM}p1" "$ARM_BOOT_DIR"
for f in aml_autoscript s905_autoscript emmc_autoscript u-boot-n1.bin; do
  if [[ ! -f "${ARM_BOOT_DIR}/${f}" ]]; then
    echo "Error: ${f} not found in ${ARMBIAN_IMG} boot partition" >&2
    exit 1
  fi
  sudo cp "${ARM_BOOT_DIR}/${f}" "$MNT_DIR/boot/"
done
sudo cp "${ARM_BOOT_DIR}/u-boot-n1.bin" "$MNT_DIR/boot/u-boot.ext"

echo "==> Installing NixOS onto image"
sudo nixos-install --root "$MNT_DIR" --system "$TOPLEVEL" --no-root-passwd --no-channel-copy

if [[ -n "$SSH_KEY_FILE" ]]; then
  echo "==> Injecting SSH public key into /root/.ssh/authorized_keys"
  sudo mkdir -p "$MNT_DIR/root/.ssh"
  sudo chmod 700 "$MNT_DIR/root/.ssh"
  sudo cp "$SSH_KEY_FILE" "$MNT_DIR/root/.ssh/authorized_keys"
  sudo chmod 600 "$MNT_DIR/root/.ssh/authorized_keys"
  sudo chown -R 0:0 "$MNT_DIR/root/.ssh"
fi

echo "==> Summary"
df -h "$MNT_DIR" "$MNT_DIR/boot"
echo "==> Done! Image ready at: ${OUT_IMG}"
