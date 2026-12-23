{ inputs, ... }: {
  imports = [ inputs.treefmt-nix.flakeModule ];

  perSystem = { pkgs, lib, ... }: {
    # https://flake.parts/options/treefmt-nix.html
    treefmt = {
      projectRootFile = "flake.nix";
      settings.excludes = [
        "flake.lock"
        "Cargo.lock"
        "*.enc"
      ];

      programs = {

        nixf-diagnose = {
          enable = true;
          ignore = [
            # Broken
            "sema-primop-unknown"
          ];
          package = pkgs.writeShellApplication {
            name = "nixf-diagnose";
            text = ''
              ${lib.getExe pkgs.nixf-diagnose} "$@" || exit $(( $? == 1 ? 0 : $? ))
            '';
          };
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
        nixfmt = {
          enable = true;
          strict = true;
          priority = 4;
        };

        rustfmt = {
          enable = true;
          edition =
            (fromTOML (builtins.readFile (inputs.nix-secrets + /Cargo.toml))).workspace.package.edition;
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
          settings.formatting = {
            reorder_arrays = true;
            align_entries = true;
            allowed_blank_lines = 1;
          };
        };

        pinact = {
          enable = true;
          priority = 1;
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
          priority = 2;
        };
        actionlint = {
          enable = true;
          priority = 3;
        };
        zizmor = {
          enable = true;
          priority = 4;
        };

        keep-sorted = {
          enable = true;
          priority = -1;
        };

        xmllint.enable = true;

      };
    };
  };
}
