{ lib, ... }: {
  imports = [ ./activationScripts.nix ];

  options.security.nix-secrets.activate.method = lib.mkOption {
    description = "Method used to activate nix-secrets secrets and templates.";
    type = lib.types.enum [ "activationScripts" ];
    default = "activationScripts";
    # example = TODO;
  };
}
