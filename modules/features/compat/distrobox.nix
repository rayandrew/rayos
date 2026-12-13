{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.ray.compat.distrobox.enable = lib.mkEnableOption "Distrobox with Podman";

  config = lib.mkIf config.ray.compat.distrobox.enable {
    virtualisation.podman.enable = true;
    environment.systemPackages = [ pkgs.distrobox ];
  };
}
