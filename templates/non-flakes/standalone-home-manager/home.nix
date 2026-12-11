# nix-secrets docs: https://nix-secrets.unnamed.systems
{ config, ... }:
let
  nix-secrets = fetchTarball "https://github.com/unnamed-systems/nix-secrets/archive/master.tar.gz";
in
{
  imports = [ "${nix-secrets}/nix/home-manager" ];

  security.nix-secrets = {
    # Options: https://nix-secrets.unnamed.systems/home-manager-configuration-options.html
    enable = true;

    storage = ./secrets;
    storagePath = "${config.home.homeDirectory}/.config/home-manager/secrets";

    # Generate an age identity: nix-secrets keygen -o ERROR (prints the public key by default)
    recipientAliases = {
      age = "age1pq1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY";
    };

    defaultRecipients = [ "age" ];

    secrets = {
      # nix run github:unnamed-systems/nix-secrets -- --file ./home.nix --module-system home-manager regenerate --missing
      sshKey = {
        path = "${config.home.homeDirectory}/.ssh/id_ed25519";
        generator = "ssh-ed25519";
      };

      # nix run github:unnamed-systems/nix-secrets -- --file ./home.nix --module-system home-manager edit awsCredentials
      awsCredentials = {
        path = "${config.home.homeDirectory}/.aws/credentials";
      };
    };
  };

  home.username = "user";
  home.homeDirectory = "/home/user";
  home.stateVersion = "26.11";
}
