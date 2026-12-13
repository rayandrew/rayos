{ config, lib, ... }:
{
  options.ray.profiles.agentHost.enable =
    lib.mkEnableOption "the agent host profile: Incus boxes on ZFS";

  config = lib.mkIf config.ray.profiles.agentHost.enable {
    ray = {
      isolation.incus.enable = lib.mkDefault true;
      hardware.zfs.enable = lib.mkDefault true;
      network.tailscale.enable = lib.mkDefault true;
      network.ssh.enable = lib.mkDefault true;
    };
  };
}
