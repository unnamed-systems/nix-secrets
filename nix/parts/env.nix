{ moduleSystem }:
{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;

  packages = lib.optional cfg.installPackage cfg.package;
in
{
  config = lib.mkIf cfg.enable (
    if moduleSystem == "home-manager" then
      { home = { inherit packages; }; }
    else if moduleSystem == "hjem" then
      { inherit packages; }
    else if
      builtins.elem moduleSystem [
        "nixos"
        "nix-darwin"
      ]
    then
      { environment.systemPackages = packages; }
    else
      {
        warnings = lib.optional cfg.installPackage "Unknown module system ${moduleSystem}: install nix-secrets package manually.";
      }
  );
}
