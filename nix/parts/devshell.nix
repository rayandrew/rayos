{
  perSystem =
    { pkgs, config, ... }:
    {
      devShells.default = pkgs.mkShell {
        packages = [
          pkgs.just
          pkgs.nixos-rebuild
          config.treefmt.build.wrapper
        ];
      };
    };
}
