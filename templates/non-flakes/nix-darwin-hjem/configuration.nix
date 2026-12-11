# nix-secrets docs: https://nix-secrets.unnamed.systems
let
  nix-secrets = fetchTarball "https://github.com/unnamed-systems/nix-secrets/archive/master.tar.gz";
  hjem = fetchTarball "https://github.com/feel-co/hjem/archive/main.tar.gz";
in
{
  imports = [ (import hjem).darwinModules.default ];

  hjem.users.user = { config, ... }: {
    imports = [ "${nix-secrets}/nix/hjem" ];

    security.nix-secrets = {
      # Options: https://nix-secrets.unnamed.systems/hjem-configuration-options.html
      enable = true;

      storage = ./secrets;
      storagePath = "/etc/nix-darwin/secrets";

      # Generate an age identity: nix-secrets keygen -o ERROR (prints the public key by default)
      recipientAliases = {
        age = "age1pq1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY";
      };

      defaultRecipients = [ "age" ];

      secrets = {
        # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix --module-system nix-darwin --hjem user regenerate --missing
        sshKey = {
          path = "${config.directory}/.ssh/id_ed25519";
          generator = "ssh-ed25519";
        };

        # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix --module-system nix-darwin --hjem user edit awsCredentials
        awsCredentials = {
          path = "${config.directory}/.aws/credentials";
        };
      };
    };
  };

  users.users.user = {
    home = "/Users/user";
    createHome = true;
  };

  system.stateVersion = 7;
}
