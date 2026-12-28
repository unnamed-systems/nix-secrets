{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;
in
{
  imports = [ ./activationScripts.nix ];

  options.security.nix-secrets.activate.method = lib.mkOption {
    description = ''
      Method used to activate nix-secrets secrets and templates

      On finix secrets and templates are activated by the
      system activation scripts (`system.activation.scripts`).
    '';
    type = lib.types.enum [ "activationScripts" ];
    default = "activationScripts";
  };

  config.assertions = lib.optional (cfg.enable && cfg.activate.enable) {
    assertion = config.system.activation.enable;
    message = ''
      `security.nix-secrets` is activated by the system activation scripts, but
      `system.activation.enable` is disabled so secrets and templates would never be deployed.
      Enable `system.activation.enable` or disable `security.nix-secrets.activate.enable`.
    '';
  };
}
