{ lib, ... }: {
  imports = [
    ../core/default.nix

    (lib.modules.importApply ../parts/env.nix { moduleSystem = "finix"; })
    (lib.modules.importApply ../parts/identityPaths.nix { moduleSystem = "finix"; })
    (lib.modules.importApply ../parts/manifest.nix { moduleSystem = "finix"; })
    (lib.modules.importApply ../parts/neededForUsers.nix { moduleSystem = "finix"; })
    (lib.modules.importApply ../parts/path.nix { moduleSystem = "finix"; })
    (lib.modules.importApply ../parts/permissions.nix { moduleSystem = "finix"; })

    ./activate
    ./triggers.nix
  ];
}
