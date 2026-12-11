# nix-secrets docs: https://nix-secrets.unnamed.systems
{ config, ... }:
let
  nix-secrets = fetchTarball "https://github.com/unnamed-systems/nix-secrets/archive/master.tar.gz";
in
{
  imports = [ "${nix-secrets}/nix/nixos" ];

  security.nix-secrets = {
    # Options: https://nix-secrets.unnamed.systems/nixos-configuration-options.html
    enable = true;

    storage = ./secrets;
    storagePath = "/etc/nixos/secrets";

    # Generate an age identity: nix-secrets keygen -o /var/lib/nix-secrets/identities.txt (prints the public key by default)
    recipientAliases = {
      age = "age1pq1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY";
    };

    defaultRecipients = [ "age" ];

    secrets = {
      "user/hashedPassword" = {
        neededForUsers = true;
      };

      # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix regenerate --missing
      sshKey = {
        path = "${config.users.users.user.home}/.ssh/id_ed25519";
        owner = "user";
        generator = "ssh-ed25519";
      };

      # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix edit awsCredentials
      awsCredentials = {
        path = "${config.users.users.user.home}/.aws/credentials";
        owner = "user";
      };
    };
  };

  users.users.user = {
    isNormalUser = true;
    home = "/home/user";
    hashedPasswordFile = config.security.nix-secrets.secrets."user/hashedPassword".path;
  };

  system.stateVersion = "26.11";
}
