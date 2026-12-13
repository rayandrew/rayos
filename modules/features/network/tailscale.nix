{ config, lib, ... }:
{
  options.ray.network.tailscale.enable = lib.mkEnableOption "Tailscale";

  config = lib.mkIf config.ray.network.tailscale.enable {
    services.tailscale.enable = true;
  };
}
