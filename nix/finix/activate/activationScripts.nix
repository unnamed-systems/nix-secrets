{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;
in
{
  config.system.activation.scripts =
    lib.mkIf (cfg.enable && cfg.activate.enable && cfg.activate.method == "activationScripts")
      {
        nixSecretsActivate = {
          deps = [
            "specialfs"
            "users"
          ];
          text = cfg.activate.command false;
        };

        nixSecretsActivateBeforeUsers = {
          deps = [ "specialfs" ];
          text = cfg.activate.command true;
        };

        users.deps = [ "nixSecretsActivateBeforeUsers" ];
      };
}
