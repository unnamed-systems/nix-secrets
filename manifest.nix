let
  call =
    {
      isFlake,
      path,
      moduleSystem,
      configPrefix,
      manifestArgs,
      # isFlake = false
      attr,
      # isFlake = true
      outputName,
      configurationName,
      # internal
      versionCli,
      versionNixBuildCommand,
    }:
    # types
    assert (builtins.isBool isFlake) || throw "`isFlake` must be a boolean";
    assert
      (builtins.all builtins.isString [
        path
        moduleSystem
        configPrefix
        manifestArgs
        attr
        outputName
        configurationName
      ])
      || throw "All arguments except `isFlake` must be strings";
    # shared
    assert (path != "") || throw "`path` is required";
    assert (configPrefix != "") || throw "`configPrefix` is required";
    assert (manifestArgs != "") || throw "`manifestArgs` is required";
    assert
      (
        moduleSystem != ""
        -> builtins.elem moduleSystem [
          "nixos"
          "home-manager"
          "nix-darwin"
          "finix"
          # Hjem is not listed because standalone Hjem consumes its manifest file, whereas nix-secrets is a module.
        ]
      )
      || throw "Unknown module system: ${builtins.toJSON moduleSystem}";
    # flakes
    assert isFlake -> attr == "" || throw "Flakes do not support `attr`";
    assert isFlake -> configurationName != "" || throw "Flakes require `configurationName`";
    assert
      isFlake
      ->
        ((moduleSystem != "") != (outputName != ""))
        || throw "Flakes require either `moduleSystem` or `outputName`, but not both";
    # non-flakes
    assert !isFlake -> moduleSystem != "" || throw "Non-flakes require `moduleSystem`";
    assert !isFlake -> outputName == "" || throw "Non-flakes do not support `outputName`";
    assert !isFlake -> configurationName == "" || throw "Non-flakes do not support `configurationName`";
    let
      parsedConfigPrefix = builtins.fromJSON configPrefix;
    in
    assert
      (builtins.isList parsedConfigPrefix && builtins.all builtins.isString parsedConfigPrefix)
      || throw "`configPrefix` must be a JSON list of strings";
    let
      # https://github.com/NixOS/nixpkgs/blob/9f4312b03590c8e9c83c80b142c9ec942586361d/lib/strings.nix#L1504
      escapeNixIdentifier =
        let
          # see https://nix.dev/manual/nix/2.26/language/identifiers#keywords
          nixKeywords = [
            "assert"
            "else"
            "if"
            "in"
            "inherit"
            "let"
            "or"
            "rec"
            "then"
            "with"
          ];
          # Regex from https://github.com/NixOS/nix/blob/d048577909e383439c2549e849c5c2f2016c997e/src/libexpr/lexer.l#L91
          matchIdentifier = builtins.match "[a-zA-Z_][a-zA-Z0-9_'-]*";
          escapeDollars = builtins.replaceStrings [ "$" ] [ "\\$" ];
          escapeNixString = s: escapeDollars (builtins.toJSON s);
        in
        s: if matchIdentifier s != null && !builtins.elem s nixKeywords then s else escapeNixString s;

      showAttrPath = builtins.concatMapStringsSep "." escapeNixIdentifier;

      getAttrByPath =
        attrPath: default: set:
        let
          lenParts = builtins.length attrPath;
          getAttrByPath' =
            n: s:
            (
              if n == lenParts then
                s
              else
                let
                  attr = builtins.elemAt attrPath n;
                in
                if s ? ${attr} then getAttrByPath' (n + 1) s.${attr} else default
            );
        in
        getAttrByPath' 0 set;

      setAttrByPath =
        attrPath: value:
        let
          lenParts = builtins.length attrPath;
          setAttrByPath' =
            n: if n == lenParts then value else { ${builtins.elemAt attrPath n} = setAttrByPath' (n + 1); };
        in
        setAttrByPath' 0;

      flakeConfiguration =
        (builtins.getFlake path).${
          if outputName != "" then
            outputName
          else
            {
              nixos = "nixosConfigurations";
              home-manager = "homeConfigurations";
              nix-darwin = "darwinConfigurations";
              finix = "finixConfigurations";
            }
            .${moduleSystem}
        }.${configurationName};

      fileConfiguration =
        let
          configuration = if attr == "" then path else (import path).${attr};
        in
        if moduleSystem == "nixos" then
          import <nixpkgs/nixos> { inherit configuration; }
        else if moduleSystem == "home-manager" then
          # https://github.com/nix-community/home-manager/blob/3b8140d21fa0a70b1b38c2ed29853dfe686234a6/home-manager/home-manager#L234
          import <home-manager/modules> {
            inherit configuration;
            pkgs = import <nixpkgs> { };
            # check = true;
          }
        else if moduleSystem == "nix-darwin" then
          # https://github.com/nix-darwin/nix-darwin/blob/663d8b962a11cda261b6e9f14e03911fac94baf0/pkgs/nix-tools/darwin-rebuild.sh#L195
          import <darwin> { inherit configuration; }
        else if moduleSystem == "finix" then
          # https://github.com/finix-community/examples/blob/7572caa94d1497c7053b9c1566a8ef4eb3560041/installations/channels/system.nix
          let
            pkgs = import <nixpkgs> { };
          in
          (import <finix>).lib.finixSystem {
            inherit (pkgs) lib;
            modules = [
              { nixpkgs.pkgs = pkgs; }
              configuration
            ];
          }
        else
          throw "unreachable";

      cfgPath = [
        "config"
      ]
      ++ parsedConfigPrefix
      ++ [
        "security"
        "nix-secrets"
      ];

      configuration = (if isFlake then flakeConfiguration else fileConfiguration).extendModules {
        modules = [ (setAttrByPath (cfgPath ++ [ "inManifestBuild" ]) true) ];
      };

      manifest = getAttrByPath (cfgPath ++ [ "manifest" ]) (throw ''
        Manifest is not found at `${showAttrPath (cfgPath ++ [ "manifest" ])}`.
        Did you import the nix-secrets module?
      '') configuration;
    in
    manifest ({ inherit versionCli versionNixBuildCommand; } // (builtins.fromJSON manifestArgs));
in
{
  __functor =
    _self:
    {
      versionCli ? null,
      versionNixBuildCommand ? null,
      ...
    }@args:
    let
      majorMinor =
        v:
        let
          parts = builtins.splitVersion v;
        in
        [
          (builtins.elemAt parts 0)
          (builtins.elemAt parts 1)
        ];
    in
    assert
      # Skip check unless both versions are provided.
      (
        versionCli != null && versionNixBuildCommand != null
        -> majorMinor versionCli == majorMinor versionNixBuildCommand
      )
      || throw ''
        Version mismatch between the CLI and `nixBuildCommand`.
        `nixBuildCommand` is `${toString versionNixBuildCommand}`, but the CLI is `${toString versionCli}`.
        Update the CLI to the same minor version as `nixBuildCommand`.
      '';
    call (
      {
        inherit versionCli;
        inherit versionNixBuildCommand;
      }
      // builtins.removeAttrs args [
        "versionCli"
        "versionNixBuildCommand"
      ]
    );
  __functionArgs = builtins.functionArgs call // {
    versionCli = true;
    versionNixBuildCommand = true;
  };
}
