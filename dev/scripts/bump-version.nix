{
  perSystem = { pkgs, ... }: {
    apps.bump-version.program = pkgs.writeShellApplication {
      name = "bump-version";
      runtimeInputs = with pkgs; [
        cargo
        cargo-edit
        git
        jq
      ];
      text = ''
        confirm() {
          read -r -p "$1 [Y/n] " answer
          [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]
        }

        die() {
          echo "$1" >&2
          exit 1
        }

        confirm "Current branch is '$(git branch --show-current)'. Continue?" || exit 0

        files=(Cargo.toml Cargo.lock)
        git diff --quiet HEAD -- "''${files[@]}" || {
          git status --short -- "''${files[@]}"
          die "Uncommitted changes in Cargo files."
        }

        current=$(cargo metadata --no-deps --format-version 1 | jq --raw-output '.packages[0].version')
        read -r -p "Next version (current: v$current): " version
        [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Invalid version format (expected X.Y.Z, e.g. 0.1.2)."

        cargo set-version "$version"
        git diff -- "''${files[@]}"

        confirm "Commit changes?" || exit 0
        git commit --only --message "Cargo: bump version to v$version" -- "''${files[@]}"

        if confirm "Tag v$version?"; then
          git tag --annotate "v$version" --message "Release v$version"
        fi

        if confirm "Push commit and tags?"; then
          git push origin HEAD --follow-tags
        fi
      '';
    };
  };
}
