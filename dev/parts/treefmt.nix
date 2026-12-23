{ inputs, ... }: {
  imports = [ inputs.treefmt-nix.flakeModule ];

  perSystem = _: {
    # https://flake.parts/options/treefmt-nix.html
    treefmt = {
      projectRootFile = "flake.nix";

      programs = {
        nixfmt = {
          enable = true;
          strict = true;
          priority = 1;
        };
        deadnix = {
          enable = true;
          priority = 2;
        };
        statix = {
          enable = true;
          priority = 3;
        };

        rustfmt = {
          enable = true;
          edition =
            (builtins.fromTOML (builtins.readFile (inputs.nix-secrets + /Cargo.toml)))
            .workspace.package.edition;
        };

        mdformat = {
          enable = true;
        };

        taplo = {
          enable = true;
          settings = {
            formatting = {
              reorder_arrays = true;
              align_entries = true;
              allowed_blank_lines = 1;
            };
          };
        };
      };
    };
  };
}
