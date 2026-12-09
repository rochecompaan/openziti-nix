{
  description = "OpenZiti packages and NixOS modules (ziti-cli, ziti-edge-tunnel)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems =
        f:
        builtins.listToAttrs (
          map (system: {
            name = system;
            value = f system;
          }) systems
        );

      overlay =
        final: prev:
        let
          # Ziti v2 requires Go >= 1.27.1. Prefer nixpkgs' default buildGoModule
          # when it already meets the minimum, otherwise fall back to
          # buildGo127Module without overriding Go globally.
          zitiBuildGoModule =
            if prev.lib.versionAtLeast prev.buildPackages.go.version "1.27.1" then
              prev.buildGoModule
            else if
              prev ? buildGo127Module
              && prev.buildPackages ? go_1_27
              && prev.lib.versionAtLeast prev.buildPackages.go_1_27.version "1.27.1"
            then
              prev.buildGo127Module
            else
              prev.buildGoModule;
        in
        {
          stc = prev.stc or (final.callPackage ./pkgs/stc { });
          ziti_1 = final.callPackage ./pkgs/ziti {
            buildGoModule = zitiBuildGoModule;
            version = "1.6.15";
            srcHash = "sha256-Lvm7iWKDx3IYUsWTzrpuEaKSp0A/5zUGO+XxOJwzCkY=";
            vendorHash = "sha256-nGOSIwyIYYN1lKMDbQIuv2Sui6Y1f8A3/7RldSe1u4s=";
            modulePath = "github.com/openziti/ziti";
          };
          ziti_2 = final.callPackage ./pkgs/ziti {
            buildGoModule = zitiBuildGoModule;
          };
          ziti = final.ziti_2;
          ziti-edge-tunnel = final.callPackage ./pkgs/ziti-edge-tunnel { };
        };

      mkPkgs =
        system:
        import nixpkgs {
          inherit system;
          overlays = [ overlay ];
        };
    in
    {
      overlays.default = overlay;

      packages = forAllSystems (
        system:
        let
          pkgs = mkPkgs system;
        in
        {
          inherit (pkgs)
            ziti
            ziti_1
            ziti_2
            ziti-edge-tunnel
            ;
          default = pkgs.ziti;
        }
      );

      checks = forAllSystems (
        system:
        let
          pkgs = mkPkgs system;
        in
        {
          ziti-v2-default = pkgs.runCommand "ziti-v2-default-check" { } ''
            test "${pkgs.ziti.version}" = "${pkgs.ziti_2.version}"
            case "${pkgs.ziti_1.version}" in
              1.*) ;;
              *) exit 1 ;;
            esac
            ${pkgs.ziti}/bin/ziti version | ${pkgs.gnugrep}/bin/grep -F "v${pkgs.ziti.version}"
            touch $out
          '';
        }
      );

      # Use tree wrapper so `nix fmt .` works without deprecation
      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      nixosModules = {
        ziti = import ./modules/ziti;
        ziti-edge-tunnel = import ./modules/ziti-edge-tunnel;
        ziti-router = import ./modules/ziti-router;
        withOverlays =
          { lib, ... }:
          {
            nixpkgs.overlays = [ overlay ];
          };
        default =
          { lib, ... }:
          {
            imports = [
              self.nixosModules.withOverlays
              self.nixosModules.ziti
              self.nixosModules.ziti-edge-tunnel
              self.nixosModules.ziti-router
            ];
          };
      };
    };
}
