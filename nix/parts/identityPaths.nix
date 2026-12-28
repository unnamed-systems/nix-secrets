{ moduleSystem }:
assert builtins.elem moduleSystem [
  "finix"
  "hjem"
  "home-manager"
  "nix-darwin"
  "nixos"
];
{ lib, config, ... }:
let
  cfg = config.security.nix-secrets;

  defaultPath =
    escape:
    let
      subpath = "/nix-secrets/identities.txt";
      path =
        {
          hjem =
            if escape then
              "\${config.xdg.config.directory}${subpath}"
            else
              "${config.xdg.config.directory}${subpath}";
          home-manager =
            if escape then "\${config.xdg.configHome}${subpath}" else "${config.xdg.configHome}${subpath}";
          nix-darwin = "/Library/Application Support${subpath}";
          nixos = "/var/lib${subpath}";
          finix = "/var/lib${subpath}";
        }
        .${moduleSystem};
    in
    if escape then builtins.toJSON path else path;

  sshHostKeysSupported = builtins.elem moduleSystem [
    "finix"
    "nix-darwin"
    "nixos"
  ];
  supportedKeyTypes = [
    "ed25519"
    "rsa"
  ];

  # finix does not describe host keys as `{ path, type }` like NixOS does
  finixHostKeyPattern = "ssh_host_(${builtins.concatStringsSep "|" supportedKeyTypes})_key";
  isFinixHostKey = path: builtins.match finixHostKeyPattern (baseNameOf path) != null;

  hostKeyPaths =
    if moduleSystem == "finix" then
      builtins.filter isFinixHostKey (map toString (config.services.openssh.settings.HostKey or [ ]))
    else
      map (k: k.path) (
        builtins.filter (k: builtins.elem k.type supportedKeyTypes) config.services.openssh.hostKeys
      );
in
{
  options.security.nix-secrets = {

    identityPaths = lib.mkOption {
      description = ''
        Paths to identity files used for secret encryption and decryption.

        For security reasons, identity files are kept outside of the Nix store.

        Defaults to the identity path `${defaultPath true}`${
          lib.optionalString sshHostKeysSupported (
            if moduleSystem == "finix" then
              " and the RSA and ED25519 SSH keys named `ssh_host_rsa_key` and `ssh_host_ed25519_key` from the `services.openssh.settings.HostKey`"
            else
              " and the RSA and ED25519 SSH keys from the `services.openssh.hostKeys`"
          )
        }.
      '';
      type = lib.types.listOf (
        lib.types.pathWith {
          inStore = if cfg.ciMode.enableDangerously && cfg.ciMode.storePathIdentities then null else false;
          absolute = null;
        }
      );
      default = [ (defaultPath false) ] ++ lib.optionals sshHostKeysSupported hostKeyPaths;
      defaultText = lib.literalExpression ''
        [ ${defaultPath true} ]${
          lib.optionalString sshHostKeysSupported (
            if moduleSystem == "finix" then
              ''

                ++ builtins.filter
                (path: builtins.match ${lib.strings.escapeNixString finixHostKeyPattern} (baseNameOf path) != null)
                (map toString config.services.openssh.settings.HostKey)
              ''
            else
              ''

                ++ map (k: k.path) (
                  builtins.filter
                  (k: builtins.elem k.type [${
                    lib.concatMapStringsSep " " lib.strings.escapeNixString supportedKeyTypes
                  })
                  config.services.openssh.hostKeys
                )
              ''
          )
        }
      '';
      example = [
        "/var/lib/nix-secrets/identities.txt"
        "/home/user/keys.txt"
        "/home/user/.ssh/id_ed25519"
      ];
    };

  };
}
