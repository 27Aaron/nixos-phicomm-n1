{
  description = "NixOS hardware module and installation configurations for Phicomm N1 (Amlogic S905D)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      forAllSystems = lib.genAttrs [
        "aarch64-linux"
        "x86_64-linux"
        "aarch64-darwin"
      ];
      pkgsAarch64 = nixpkgs.legacyPackages.aarch64-linux;
    in
    {
      nixosModules = {
        phicomm-n1 = import ./modules/phicomm-n1.nix;
        usb-image = import ./modules/usb-image.nix;
        default = self.nixosModules.phicomm-n1;
      };

      packages.aarch64-linux = {
        firmware = pkgsAarch64.callPackage ./pkgs/firmware.nix { };
        uboot = pkgsAarch64.callPackage ./pkgs/uboot.nix { };
        usbImage = self.nixosConfigurations.usb-image.config.system.build.sdImage;
      };

      nixosConfigurations = {
        usb-image = lib.nixosSystem {
          system = "aarch64-linux";
          modules = [
            ./hosts/usb-image.nix
            {
              hardware.phicommN1.usbImage = {
                emmcSystem = self.nixosConfigurations.emmc.config.system.build.toplevel;
                emmcExt4System = self.nixosConfigurations.emmc-ext4.config.system.build.toplevel;
              };
            }
          ];
        };

        emmc = lib.nixosSystem {
          system = "aarch64-linux";
          modules = [ ./hosts/emmc.nix ];
        };

        emmc-ext4 = lib.nixosSystem {
          system = "aarch64-linux";
          modules = [ ./hosts/emmc-ext4.nix ];
        };
      };

      checks.aarch64-linux = {
        firmware = self.packages.aarch64-linux.firmware;
        uboot = self.packages.aarch64-linux.uboot;
        install-emmc = pkgsAarch64.callPackage ./pkgs/install-emmc.nix {
          n1Uboot = self.packages.aarch64-linux.uboot;
        };
        usb-image-toplevel = self.nixosConfigurations.usb-image.config.system.build.toplevel;
        emmc-toplevel = self.nixosConfigurations.emmc.config.system.build.toplevel;
        emmc-ext4-toplevel = self.nixosConfigurations.emmc-ext4.config.system.build.toplevel;
      };

      templates.default = {
        path = ./examples;
        description = "Downstream NixOS flake template for Phicomm N1 (eMMC + USB installer)";
      };

      formatter = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        pkgs.writeShellScriptBin "nixfmt-tree" ''
          exec ${lib.getExe pkgs.nixfmt-tree} --tree-root-file flake.nix "$@"
        ''
      );
    };
}
