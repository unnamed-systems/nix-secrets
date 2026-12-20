{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;

  # `reloadUnits` and `restartUnits` name systemd units btw
  withTriggers =
    attr:
    lib.mapAttrsToList (name: _: "security.nix-secrets.${attr}.${lib.strings.escapeNixIdentifier name}")
      (
        lib.filterAttrs (
          _name: value: value.enable && (value.reloadUnits != [ ] || value.restartUnits != [ ])
        ) cfg.${attr}
      );
in
{
  config.assertions = lib.optionals cfg.enable (
    lib.concatMap
      (
        attr:
        let
          offenders = withTriggers attr;
        in
        lib.optional (offenders != [ ]) {
          assertion = false;
          message = ''
            `reloadUnits` and `restartUnits` are not supported on finix because they rely on systemd. Remove them from:
            ${lib.concatMapStringsSep "\n" (offender: "- `${offender}`") offenders}
          '';
        }
      )
      [
        "secrets"
        "templates"
      ]
  );
}
