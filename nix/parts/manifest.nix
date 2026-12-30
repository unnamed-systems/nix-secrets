{ moduleSystem }:
{
  lib,
  config,
  pkgs,
  osClass,
  ...
}:
let
  cfg = config.security.nix-secrets;

  keepEnabled = lib.filterAttrs (_name: value: value.enable);
  enabledSecrets = keepEnabled cfg.secrets;
  enabledTemplates = keepEnabled cfg.templates;

  triggers =
    value:
    if moduleSystem == "finix" then
      {
        reload = value.finit.reload;
        restart = value.finit.restart;
      }
    else
      {
        reload = value.reloadUnits;
        restart = value.restartUnits;
      };
in
{
  options.security.nix-secrets.manifest = lib.mkOption {
    description = ''
      JSON manifest generated from the nix-secrets configuration.

      The manifest is used by the nix-secrets CLI to access information about
      configured secrets and templates.
    '';
    type = lib.types.functionTo lib.types.package;
    default =
      let
        call =
          {
            withGenerators ? [ ],
            withAllGenerators ? false,
          }:
          assert withGenerators != [ ] -> !withAllGenerators;
          pkgs.writeText "nix-secrets_manifest.json" (
            builtins.toJSON {
              inherit (cfg)
                storage
                identityPaths
                storagePath
                generationsDir
                generationsForUsersDir
                baseDir
                baseForUsersDir
                ;

              # TODO: options
              inherit moduleSystem;
              initSystem =
                {
                  nixos = "systemd";
                  nix-darwin = "launchd";
                  finix = "finit";
                  home-manager =
                    if config.systemd.user.enable or false then
                      "systemd"
                    else if config.launchd.enable or false then
                      "launchd"
                    else
                      null;
                  hjem =
                    if (osClass || null) == "finix" then
                      "finit"
                    else if pkgs.stdenv.hostPlatform.isLinux then
                      "systemd"
                    else if pkgs.stdenv.hostPlatform.isDarwin then
                      "launchd"
                    else
                      null;
                }
                .${moduleSystem} or null;

              activationMethod = cfg.activate.method;
              usePlaceholders = cfg.ciMode.enableDangerously && cfg.ciMode.usePlaceholders;

              secrets = lib.mapAttrsToList (_name: value: {
                inherit (value)
                  name
                  recipients
                  isIdentity
                  placeholder
                  neededForUsers
                  path
                  owner
                  group
                  mode
                  templateKey
                  isSymlink
                  storage
                  storagePath
                  trimTrailingNewline
                  ;

                triggers = triggers value;

                generator =
                  if builtins.elem value.name withGenerators || withAllGenerators then
                    value.generator
                  else
                    lib.mapNullable builtins.unsafeDiscardStringContext value.generator;
              }) enabledSecrets;

              templates = lib.mapAttrsToList (_name: value: {
                inherit (value)
                  name
                  content
                  neededForUsers
                  path
                  owner
                  group
                  mode
                  isSymlink
                  ;

                triggers = triggers value;
              }) enabledTemplates;
            }
          );
      in
      {
        __functor =
          _self:
          {
            versionCli ? null,
            versionNixBuildCommand ? null,
            ...
          }@args:
          let
            majorMinor =
              v:
              let
                parts = builtins.splitVersion v;
              in
              [
                (builtins.elemAt parts 0)
                (builtins.elemAt parts 1)
              ];
          in
          # If the wrapped CLI package is outdated, both assertions will fail.
          # Check versionCli first because its error message is more user-friendly.
          assert
            # Skip check unless both versions are provided.
            (versionCli != null && cfg.version != null -> majorMinor versionCli == majorMinor cfg.version)
            || throw ''
              Version mismatch between the CLI and the Nix module.
              The Nix module is `${toString cfg.version}`, but the CLI is `${toString versionCli}`.
              Update the CLI to the same minor version as the module.
            '';
          assert
            # Skip check unless both versions are provided.
            (
              versionNixBuildCommand != null && cfg.version != null
              -> majorMinor versionNixBuildCommand == majorMinor cfg.version
            )
            || throw ''
              Version mismatch between `nixBuildCommand` and the Nix module.
              The Nix module is `${toString cfg.version}`, but `nixBuildCommand` is `${toString versionNixBuildCommand}`.
              Update `nixBuildCommand` (if it is wrapped in the CLI, update the CLI itself) to the same minor version as the module.
            '';
          call (
            removeAttrs args [
              "versionCli"
              "versionNixBuildCommand"
            ]
          );
        __functionArgs = builtins.functionArgs call // {
          versionCli = true;
          versionNixBuildCommand = true;
        };
      };
    readOnly = true;
    internal = true;
  };
}
