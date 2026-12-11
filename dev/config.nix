{ lib, ... }: {
  debug = true;

  systems = lib.systems.flakeExposed;

  imports = [
    ./parts/shell.nix
    ./parts/treefmt.nix
    ./scripts/docs.nix
    ./scripts/update-templates.nix
    ./tests/default.nix
  ];
}
