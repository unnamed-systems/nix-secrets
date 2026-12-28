{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;
in
{
  config =
    lib.mkIf (cfg.enable && cfg.activate.enable && cfg.activate.method == "activationScripts")
      {
        assertions = [
          {
            assertion = config.system.activation.enable;
            message = ''
              nix-secrets activation method is set to system activation scripts, but
              `system.activation.enable` is disabled.
              Enable `system.activation.enable`.
            '';
          }
        ];

        # `initctl` must be on the activation PATH for finix triggers.
        system.activation.path = [ config.finit.package ];

        system.activation.scripts = {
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
      };
}
