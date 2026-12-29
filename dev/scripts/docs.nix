{ inputs, ... }: {
  perSystem = { pkgs, system, ... }: {
    apps.serve-docs.program = pkgs.writeShellApplication {
      name = "serve-docs";
      runtimeInputs = [ pkgs.serve ];
      text = ''
        exec serve --symlinks ${inputs.nix-secrets.packages.${system}.docs} "$@"
      '';
    };
  };
}
