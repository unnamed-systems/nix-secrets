{ lib, ... }:
let
  mkDescription =
    attr: kind: verb:
    let
      subject = if attr == "secrets" then "secret" else "template";
      content = if attr == "secrets" then "decrypted content" else "rendered content";
      target = if kind == "systemd" then "Systemd units" else "Finit services";
      note =
        if kind == "systemd" then
          ''
            \> On NixOS this triggers system units. On Home Manager and Hjem it triggers user units.
            \> On finix and nix-darwin these options are ignored.
          ''
        else
          ''
            \> On finix, only running finit services are restarted/reloaded via `initctl`.
            \> Ignored on all other systems.
          '';
    in
    ''
      ${target} to ${verb} when the deployed ${subject} changes.

      The ${lib.toLower target} are triggered when nix-secrets deploys the ${subject} to a path that
      either does not exist yet or whose existing file does not match its ${content},
      permissions, ownership, or `isSymlink`.

      \> [!NOTE]
      ${note}
    '';

  mkTrigger =
    attr: kind: verb:
    lib.mkOption {
      description = mkDescription attr kind verb;
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = if kind == "systemd" then [ "nginx.service" ] else [ "nginx" ];
    };

  mkTriggers =
    attr:
    lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            reloadUnits = mkTrigger attr "systemd" "reload";
            restartUnits = mkTrigger attr "systemd" "restart";
            finit = {
              reload = mkTrigger attr "finit" "reload";
              restart = mkTrigger attr "finit" "restart";
            };
          };
        }
      );
    };
in
{
  options.security.nix-secrets = lib.genAttrs [ "secrets" "templates" ] mkTriggers;
}
