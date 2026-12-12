{ lib, pkgs, ... }: {
  /**
    Generate an age private key.

    *Inputs:*
    - `pq` - Whether to generate a post-quantum key (`true` by default).

    *Type:*
    `age :: { pq :: Bool; } -> Derivation`

    *Examples:*
    ```nix
    generator = "age";
    ```
    ```nix
    generator.age = {
      pq = true;
    };
    ```
  */
  config.security.nix-secrets.generators.age =
    {
      pq ? true,
    }:
    pkgs.writeShellScript "age-key-generator" ''
      ${pkgs.age}/bin/age-keygen${lib.optionalString pq " -pq"}
    '';
}
