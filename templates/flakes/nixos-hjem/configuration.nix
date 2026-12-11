# nix-secrets docs: https://nix-secrets.unnamed.systems
{ inputs, ... }: {
  hjem.users.user = { config, ... }: {
    imports = [ inputs.nix-secrets.hjemModules.default ];

    security.nix-secrets = {
      # Options: https://nix-secrets.unnamed.systems/hjem-configuration-options.html
      enable = true;

      storage = ./secrets;
      storagePath = "/etc/nixos/secrets";

      # Generate an age identity: nix-secrets keygen -o ERROR (prints the public key by default)
      recipientAliases = {
        age = "age1pq1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY";
      };

      defaultRecipients = [ "age" ];

      secrets = {
        # nix run github:unnamed-systems/nix-secrets -- --flake .#nixos --hjem user regenerate --missing
        sshKey = {
          path = "${config.directory}/.ssh/id_ed25519";
          generator = "ssh-ed25519";
        };

        # nix run github:unnamed-systems/nix-secrets -- --flake .#nixos --hjem user edit awsCredentials
        awsCredentials = {
          path = "${config.directory}/.aws/credentials";
        };
      };
    };
  };

  users.users.user = {
    isNormalUser = true;
    home = "/home/user";
  };

  system.stateVersion = "26.11";
}
