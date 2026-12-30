{ moduleSystem }:
{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;

  packages = lib.optional cfg.installPackage cfg.package;
in
{
  options.security.nix-secrets.nixBuildCommand = lib.mkOption {
    description = ''
      Command used by the nix-secrets CLI to build the manifest for the
      `security.nix-secrets.manifest` option.

      The placeholders listed below are replaced by the CLI and escaped as shell arguments:
      - `{{versionCli}}` - version of the CLI, e.g. `"1.0.0"`,
      - `{{isFlake}}` - `true` if `--flake` was passed, `false` otherwise,
      - `{{path}}` - absolute path to the flake (for `--flake`) or to the configuration file (for `--file`),
      - `{{moduleSystem}}` - `"nixos"`, `"home-manager"`, `"nix-darwin"`, or `"finix"`; `""` when `{{outputName}}` is set,
      - `{{configPrefix}}` - JSON-encoded list of strings representing the attribute path prefix in `config` leading to the target module system where the `nix-secrets` module is imported, e.g. `"[]"` or `"[\"home-manager\",\"users\",\"alice\"]"`,
      - `{{manifestArgs}}` - JSON-encoded attrset with arguments for generating the manifest, e.g. `"{\"withAllGenerators\":true}"`,
      - `{{attr}}` - attribute in `{{path}}` to evaluate (for `--file` only, `""` for `--flake`),
      - `{{outputName}}` - name of the flake output, e.g. `"nixosConfigurations"` (for `--flake` only, `""` for `--file`),
      - `{{configurationName}}` - name of the configuration in `{{outputName}}`, i.e. the part after `"#"` in `--flake` (for `--flake` only, `""` for `--file`).
    '';
    type = lib.types.nullOr lib.types.str;
    default = "${
      lib.optionalString
        (
          (
            if moduleSystem == "finix" then
              config.services.nix-daemon.package or null
            else
              config.nix.package or null
          ) != null
        )
        "${if moduleSystem == "finix" then config.services.nix-daemon.package else config.nix.package}/bin/"
    }nix-build ${../../manifest.nix} --extra-experimental-features flakes --no-out-link --show-trace ${
      lib.optionalString (
        cfg.version != null
      ) "--argstr versionNixBuildCommand ${lib.escapeShellArg cfg.version}"
    } --argstr versionCli {{versionCli}} --arg isFlake {{isFlake}} --argstr path {{path}} --argstr moduleSystem {{moduleSystem}} --argstr configPrefix {{configPrefix}} --argstr manifestArgs {{manifestArgs}} --argstr attr {{attr}} --argstr outputName {{outputName}} --argstr configurationName {{configurationName}}";
    defaultText = lib.literalExpression ''"''${lib.optionalString (${
      if moduleSystem == "finix" then "config.services.nix-daemon.package" else "config.nix.package"
    } or null != null) "''${${
      if moduleSystem == "finix" then "config.services.nix-daemon.package" else "config.nix.package"
    }}/bin/"}nix-build ''${../../manifest.nix} --extra-experimental-features flakes --no-out-link --argstr versionNixBuildCommand ''${lib.optionalString (cfg.version != null) "''${lib.escapeShellArg config.security.nix-secrets.version}"} --argstr versionCli {{versionCli}} --arg isFlake {{isFlake}} --argstr path {{path}} --argstr moduleSystem {{moduleSystem}} --argstr configPrefix {{configPrefix}} --argstr manifestArgs {{manifestArgs}} --argstr attr {{attr}} --argstr outputName {{outputName}} --argstr configurationName {{configurationName}}"'';
    # example = TODO;
  };

  config = lib.mkIf cfg.enable (
    if moduleSystem == "home-manager" then
      { home = { inherit packages; }; }
    else if moduleSystem == "hjem" then
      { inherit packages; }
    else
      { environment.systemPackages = packages; }
  );
}
