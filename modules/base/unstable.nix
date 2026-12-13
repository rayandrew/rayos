{
  config,
  pkgs,
  rayInputs,
  ...
}:
{
  _module.args.pkgsUnstable = import rayInputs.nixpkgs-unstable {
    inherit (pkgs.stdenv.hostPlatform) system;
    inherit (config.nixpkgs) config;
  };
}
