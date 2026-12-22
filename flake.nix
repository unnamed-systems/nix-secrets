{
  description = "A postmodern secrets manager for NixOS";

  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
  };

  outputs =
    { nixpkgs, self, ... }:
    let
      inherit (nixpkgs) lib;

      systems = lib.systems.flakeExposed;
      eachSystem = f: lib.genAttrs systems (system: f system nixpkgs.legacyPackages.${system});

      devFlake =
        (import (builtins.fetchurl {
          url = "https://raw.githubusercontent.com/NixOS/flake-compat/f275e157c50c3a9a682b4c9b4aa4db7a4cd3b5f2/default.nix";
          sha256 = "sha256:0nycwx0777d451k63ghp6p5lcv791kziqgkvqzmr1qwzywkdk1cj";
        }) { src = ./dev; }).defaultNix;

      devOutputs = devFlake.inputs.flake-parts.lib.mkFlake {
        inputs = devFlake.inputs // {
          nix-secrets = self;
          self = devFlake;
        };
      } ./dev/config.nix;
    in
    {
      inherit (devOutputs)
        debug
        apps
        devShells
        checks
        formatter
        ;

      nixosModules = {
        default = self.nixosModules.nix-secrets;
        nix-secrets = ./nix/nixos/default.nix;
      };

      finixModules = {
        default = self.finixModules.nix-secrets;
        nix-secrets = ./nix/finix/default.nix;
      };

      darwinModules = {
        default = self.darwinModules.nix-secrets;
        nix-secrets = ./nix/nix-darwin/default.nix;
      };

      homeManagerModules = {
        default = self.homeManagerModules.nix-secrets;
        nix-secrets = ./nix/home-manager/default.nix;
      };

      hjemModules = {
        default = self.hjemModules.nix-secrets;
        nix-secrets = ./nix/hjem/default.nix;
      };

      templates =
        lib.concatMapAttrs
          (
            mode: _:
            lib.mapAttrs' (
              variant: _:
              lib.nameValuePair "${mode}-${variant}" {
                description = "nix-secrets ${variant} template (${mode})";
                path = ./templates/${mode}/${variant};
              }
            ) (builtins.readDir (./templates/${mode}))
          )
          (
            lib.filterAttrs (name: type: type == "directory" && !lib.hasPrefix "." name) (
              builtins.readDir ./templates
            )
          );

      packages = eachSystem (
        system: pkgs: {
          default = self.packages.${system}.nix-secrets;

          nix-secrets-unwrapped = pkgs.callPackage ./packages/nix-secrets-unwrapped.nix { };
          nix-secrets-activate-unwrapped = pkgs.callPackage ./packages/nix-secrets-activate-unwrapped.nix { };

          nix-secrets = pkgs.callPackage ./packages/nix-secrets.nix { };
          nix-secrets-activate = pkgs.callPackage ./packages/nix-secrets-activate.nix { };

          docs = pkgs.callPackage ./docs { inherit self; };
        }
      );

      overlays = {
        default = self.overlays.nix-secrets;
        nix-secrets = final: _prev: {
          nix-secrets-unwrapped = final.callPackage ./packages/nix-secrets-unwrapped.nix { };
          nix-secrets-activate-unwrapped =
            final.callPackage ./packages/nix-secrets-activate-unwrapped.nix
              { };

          nix-secrets = final.callPackage ./packages/nix-secrets.nix { };
          nix-secrets-activate = final.callPackage ./packages/nix-secrets-activate.nix { };
        };
      };
    };

  nixConfig = {
    extra-substituters = [ "https://nix-secrets.cachix.org" ];
    extra-trusted-public-keys = [
      "nix-secrets.cachix.org-1:NSwybk1LexO4kPH755itLM1t2NGegVq9YR22KlG8Vp0="
    ];
  };
}
