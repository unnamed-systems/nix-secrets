# nix-secrets docs: https://nix-secrets.unnamed.systems
let
  nix-secrets = fetchTarball "https://github.com/unnamed-systems/nix-secrets/archive/master.tar.gz";
  home-manager = fetchTarball "https://github.com/nix-community/home-manager/archive/master.tar.gz";
in
{
  imports = [ "${home-manager}/nix-darwin" ];

  home-manager.users.user = { config, ... }: {
    imports = [ "${nix-secrets}/nix/home-manager" ];

    security.nix-secrets = {
      # Options: https://nix-secrets.unnamed.systems/home-manager-configuration-options.html
      enable = true;

      storage = ./secrets;
      storagePath = "/etc/nix-darwin/secrets";

      # Generate an age identity: nix-secrets keygen -o ERROR (prints the public key by default)
      recipientAliases = {
        age = "age1pq1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY";
      };

      defaultRecipients = [ "age" ];

      secrets = {
        # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix --module-system nix-darwin --home-manager user regenerate --missing
        sshKey = {
          path = "${config.home.homeDirectory}/.ssh/id_ed25519";
          generator = "ssh-ed25519";
        };

        # nix run github:unnamed-systems/nix-secrets -- --file ./configuration.nix --module-system nix-darwin --home-manager user edit awsCredentials
        awsCredentials = {
          path = "${config.home.homeDirectory}/.aws/credentials";
        };
      };
    };

    home.stateVersion = "26.11";
  };

  users.users.user = {
    home = "/Users/user";
    createHome = true;
  };

  system.stateVersion = 7;
}
