{ config, lib, ... }:
{
  options.ray.profiles.server.enable = lib.mkEnableOption "the server profile: no desktop";

  config = lib.mkIf config.ray.profiles.server.enable {
    ray = {
      hardware.firmware.enable = lib.mkDefault true;
      network.tailscale.enable = lib.mkDefault true;
      network.ssh.enable = lib.mkDefault true;
    };
  };
}
