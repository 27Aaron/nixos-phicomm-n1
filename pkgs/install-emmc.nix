{
  lib,
  buildGoModule,
  writeShellScriptBin,
  btrfs-progs,
  coreutils,
  curl,
  dosfstools,
  e2fsprogs,
  iproute2,
  openssh,
  parted,
  systemd,
  util-linux,
  n1Uboot,
  emmcSystem ? null,
  emmcExt4System ? null,
}:

let
  unwrapped = buildGoModule {
    pname = "n1-install-emmc-unwrapped";
    version = "0.3.0";
    src = ./install-emmc;
    vendorHash = "sha256-c5FwVKMiwy/Qur7g8BMHsH+OrYXwus1otNn5yuVo5yA=";
    env.CGO_ENABLED = 0;
    ldflags = [
      "-s"
      "-w"
    ];
    preCheck = ''
      unformatted="$(find . -path ./vendor -prune -o -name '*.go' -exec gofmt -l {} +)"
      if [ -n "$unformatted" ]; then
        echo "Unformatted Go files:" >&2
        echo "$unformatted" >&2
        exit 1
      fi
      go vet ./...
    '';
  };

  runtimePath = lib.makeBinPath [
    btrfs-progs
    coreutils
    curl
    dosfstools
    e2fsprogs
    iproute2
    openssh
    parted
    systemd
    util-linux
  ];

  defaultBtrfs = if emmcSystem != null then toString emmcSystem else "";
  defaultExt4 = if emmcExt4System != null then toString emmcExt4System else "";
in
(writeShellScriptBin "n1-install-emmc" ''
  export PATH="${runtimePath}:''${PATH:-}"
  export N1_UBOOT_DIR="''${N1_UBOOT_DIR:-${n1Uboot}}"
  export N1_DEFAULT_SYSTEM_BTRFS="''${N1_DEFAULT_SYSTEM_BTRFS:-${defaultBtrfs}}"
  export N1_DEFAULT_SYSTEM_EXT4="''${N1_DEFAULT_SYSTEM_EXT4:-${defaultExt4}}"
  exec "${unwrapped}/bin/install-emmc" "$@"
'').overrideAttrs
  {
    meta = {
      description = "Full-screen TUI installer for NixOS (Btrfs or ext4) onto the internal 8GB eMMC of Phicomm N1";
      mainProgram = "n1-install-emmc";
      platforms = lib.platforms.linux;
    };
  }
