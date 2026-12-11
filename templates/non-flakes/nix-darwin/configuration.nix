# nix-secrets docs: https://nix-secrets.unnamed.systems
{ config, ... }:
let
  nix-secrets = fetchTarball "https://github.com/unnamed-systems/nix-secrets/archive/master.tar.gz";
in
{
  imports = [ "${nix-secrets}/nix/nix-darwin" ];

  security.nix-secrets = {
    # Options: https://nix-secrets.unnamed.systems/nix-darwin-configuration-options.html
    enable = true;

    storage = ./secrets;
    storagePath = "/etc/nix-darwin/secrets";

    # Generate an age identity: nix-secrets keygen -o '/Library/Application Support/nix-secrets/identities.txt' (prints the public key by default)
    recipientAliases = {
      age = "age1pq1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY";
    };

    defaultRecipients = [ "age" ];

    secrets = {
      # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix --module-system nix-darwin regenerate --missing
      sshKey = {
        path = "${config.users.users.user.home}/.ssh/id_ed25519";
        owner = "user";
        generator = "ssh-ed25519";
      };

      # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix --module-system nix-darwin edit awsCredentials
      awsCredentials = {
        path = "${config.users.users.user.home}/.aws/credentials";
        owner = "user";
      };
    };
  };

  users.users.user = {
    home = "/Users/user";
    createHome = true;
  };

  system.stateVersion = 7;
}
