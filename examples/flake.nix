{
  description = "Example downstream NixOS configuration for Phicomm N1";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixos-phicomm-n1 = {
      url = "github:27Aaron/nixos-phicomm-n1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixos-phicomm-n1,
    }:
    {
      nixosConfigurations = {
        # 1. Bootable USB image built purely with Nix (bundles n1-emmc for offline n1-install-emmc):
        #    nix build .#packages.aarch64-linux.usbImage
        n1-usb = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          modules = [
            nixos-phicomm-n1.nixosModules.default
            nixos-phicomm-n1.nixosModules.usb-image
            ./configuration.nix
            {
              hardware.phicommN1.usbImage.emmcSystem =
                self.nixosConfigurations.n1-emmc.config.system.build.toplevel;
            }
          ];
        };

        # 2. Internal 8GB eMMC system (Btrfs compress=zstd):
        #    nixos-rebuild switch --flake .#n1-emmc --target-host root@<n1-ip> --build-host localhost
        n1-emmc = nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          modules = [
            nixos-phicomm-n1.nixosModules.default
            ./configuration.nix
            {
              fileSystems."/" = {
                device = "/dev/disk/by-label/NIXOS_ROOT";
                fsType = "btrfs";
                options = [
                  "compress=zstd"
                  "discard=async"
                  "noatime"
                ];
              };

              fileSystems."/boot" = {
                device = "/dev/disk/by-label/BOOT_EMMC";
                fsType = "vfat";
                options = [
                  "fmask=0022"
                  "dmask=0022"
                  "noatime"
                ];
              };
            }
          ];
        };
      };

      packages.aarch64-linux.usbImage = self.nixosConfigurations.n1-usb.config.system.build.sdImage;
    };
}
