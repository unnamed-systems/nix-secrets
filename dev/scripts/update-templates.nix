{ lib, ... }: {
  perSystem =
    { pkgs, ... }:
    let
      flakeTargets = [
        {
          dir = "nixos";
          host = "nixos";
          profile = "nixos";
          cli_args = "--flake .#nixos";
        }
        {
          dir = "nixos-home-manager";
          host = "nixos";
          profile = "home-manager";
          cli_args = "--flake .#nixos --home-manager user";
        }
        {
          dir = "nixos-hjem";
          host = "nixos";
          profile = "hjem";
          cli_args = "--flake .#nixos --hjem user";
        }

        {
          dir = "nix-darwin";
          host = "nix-darwin";
          profile = "nix-darwin";
          cli_args = "--flake .#darwin --module-system nix-darwin";
        }
        {
          dir = "nix-darwin-home-manager";
          host = "nix-darwin";
          profile = "home-manager";
          cli_args = "--flake .#darwin --module-system nix-darwin --home-manager user";
        }
        {
          dir = "nix-darwin-hjem";
          host = "nix-darwin";
          profile = "hjem";
          cli_args = "--flake .#darwin --module-system nix-darwin --hjem user";
        }

        {
          dir = "standalone-home-manager";
          config = "home.nix";
          host = "home-manager";
          profile = "home-manager";
          cli_args = "--flake .#user --output-name homeConfigurations";
        }
      ];

      nonFlakeTargets = [
        {
          dir = "nixos";
          host = "nixos";
          profile = "nixos";
          cli_args = "--file ./configuration.nix";
        }
        {
          dir = "nixos-home-manager";
          host = "nixos";
          profile = "home-manager";
          cli_args = "--file ./configuration.nix --home-manager user";
        }
        {
          dir = "nixos-hjem";
          host = "nixos";
          profile = "hjem";
          cli_args = "--file ./configuration.nix --hjem user";
        }

        {
          dir = "nix-darwin";
          host = "nix-darwin";
          profile = "nix-darwin";
          cli_args = "--file ./configuration.nix --module-system nix-darwin";
        }
        {
          dir = "nix-darwin-home-manager";
          host = "nix-darwin";
          profile = "home-manager";
          cli_args = "--file ./configuration.nix --module-system nix-darwin --home-manager user";
        }
        {
          dir = "nix-darwin-hjem";
          host = "nix-darwin";
          profile = "hjem";
          cli_args = "--file ./configuration.nix --module-system nix-darwin --hjem user";
        }

        {
          dir = "standalone-home-manager";
          config = "home.nix";
          host = "home-manager";
          profile = "home-manager";
          cli_args = "--file ./home.nix --module-system home-manager";
        }
      ];

      definesFor = target: isFlake: [
        "host=${target.host}"
        "profile=${target.profile}"
        "cli_args=${target.cli_args}"
        "config_file=${target.config or "configuration.nix"}"
        "mode=${if isFlake then "flakes" else "non-flakes"}"
      ];

      flakeFiles = lib.concatMap (target: [
        {
          output = "flakes/${target.dir}/flake.nix";
          template = "flake.nix.j2";
          defines = definesFor target true;
        }
        {
          output = "flakes/${target.dir}/${target.config or "configuration.nix"}";
          template = "configuration.nix.j2";
          defines = definesFor target true;
        }
      ]) flakeTargets;

      nonFlakeFiles = lib.concatMap (target: [
        {
          output = "non-flakes/${target.dir}/${target.config or "configuration.nix"}";
          template = "configuration.nix.j2";
          defines = definesFor target false;
        }
      ]) nonFlakeTargets;

      files = flakeFiles ++ nonFlakeFiles;

      renderFile =
        {
          output,
          template,
          defines,
        }:
        ''
          target="templates/${output}"
          mkdir -p "$(dirname "$target")"
          minijinja-cli --strict --trim-blocks --lstrip-blocks -f yaml \
            "templates/.templates/${template}" templates/.templates/variables.yaml \
            ${lib.concatMapStringsSep " " (define: "-D ${lib.escapeShellArg define}") defines} \
            -o "$target"
        '';
    in
    {
      apps.update-templates = {
        type = "app";
        program = pkgs.writeShellApplication {
          name = "update-templates";
          runtimeInputs = [
            pkgs.git
            pkgs.minijinja
            pkgs.nix
          ];
          text = ''
            set -euo pipefail
            cd "$(git rev-parse --show-toplevel)"

            ${lib.concatMapStringsSep "\n" renderFile files}

            for dir in templates/*/*; do
              mkdir -p "$dir/secrets" && touch "$dir/secrets/.gitkeep"
            done

            nix fmt templates
          '';
        };
      };
    };
}
