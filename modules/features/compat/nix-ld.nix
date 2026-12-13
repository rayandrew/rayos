{ config, lib, ... }:
{
  options.ray.compat.nixLd.enable =
    lib.mkEnableOption "nix-ld, to run binaries built for other distros";

  config = lib.mkIf config.ray.compat.nixLd.enable {
    programs.nix-ld.enable = true;
  };
}
