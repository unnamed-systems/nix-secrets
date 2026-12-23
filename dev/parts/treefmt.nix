{ inputs, ... }: {
  imports = [ inputs.treefmt-nix.flakeModule ];

  perSystem = _: {
    # https://flake.parts/options/treefmt-nix.html
    treefmt = {
      projectRootFile = "flake.nix";

      programs = {

        deadnix = {
          enable = true;
          priority = 1;
        };
        statix = {
          enable = true;
          priority = 2;
        };
        nixfmt = {
          enable = true;
          strict = true;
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
          plugins = ps: [
            ps.mdformat-gfm
            ps.mdformat-gfm-alerts
            ps.mdformat-footnote
            ((ps.mdformat-nix-alejandra.override { alejandra = ps.pkgs.nixfmt; }).overridePythonAttrs (_: {
              doCheck = false;
            }))
          ];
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

        yamlfmt = {
          enable = true;
          settings.formatter = {
            retain_line_breaks_single = true;
            scan_folded_as_literal = true;
            pad_line_comments = 2;
            trim_trailing_whitespace = true;
            eof_newline = true;
          };
        };

        actionlint = {
          enable = true;
        };

        xmllint = {
          enable = true;
        };

      };
    };
  };
}
