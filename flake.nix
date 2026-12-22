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
    in
    {
      nixosModules = {
        phicomm-n1 = import ./modules/phicomm-n1.nix;
        default = self.nixosModules.phicomm-n1;
      };

      packages.aarch64-linux.firmware =
        nixpkgs.legacyPackages.aarch64-linux.callPackage ./pkgs/firmware.nix
          { };

      nixosConfigurations = {
        usb-test = lib.nixosSystem {
          system = "aarch64-linux";
          modules = [ ./hosts/usb-test.nix ];
        };

        emmc = lib.nixosSystem {
          system = "aarch64-linux";
          modules = [ ./hosts/emmc.nix ];
        };
      };

      checks.aarch64-linux = {
        firmware = self.packages.aarch64-linux.firmware;
        usb-test-toplevel = self.nixosConfigurations.usb-test.config.system.build.toplevel;
        emmc-toplevel = self.nixosConfigurations.emmc.config.system.build.toplevel;
      };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);
    };
}
