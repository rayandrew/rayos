{ config, lib, ... }:
let
  bridge = "incusbr0";
  inherit (config.ray.storage) disks;
  onBoxPool = disks.enable && disks.boxDisk != null;
in
{
  options.ray.isolation.incus.enable = lib.mkEnableOption "Incus for agent boxes";

  config = lib.mkIf config.ray.isolation.incus.enable {
    virtualisation.incus = {
      enable = true;
      preseed = {
        networks = [
          {
            name = bridge;
            type = "bridge";
            config = {
              "ipv4.address" = "auto";
              "ipv6.address" = "none";
            };
          }
        ];
        # A dir pool works on any disk. With a box disk, the boxes live on boxpool.
        # Incus cannot change the driver of a pool it made, so set boxDisk only on a new host.
        storage_pools = [
          (
            if onBoxPool then
              {
                name = "default";
                driver = "zfs";
                config.source = "boxpool/private/incus";
              }
            else
              {
                name = "default";
                driver = "dir";
              }
          )
        ];
        profiles = [
          {
            name = "default";
            devices = {
              eth0 = {
                name = "eth0";
                network = bridge;
                type = "nic";
              };
              root = {
                path = "/";
                pool = "default";
                type = "disk";
              };
            };
          }
        ];
      };
    };

    # Incus writes nftables rules and needs DNS and DHCP open on its bridge.
    networking.nftables.enable = true;
    networking.firewall.interfaces.${bridge} = {
      allowedTCPPorts = [ 53 ];
      allowedUDPPorts = [
        53
        67
      ];
    };

    users.users.${config.ray.user.name}.extraGroups = [ "incus-admin" ];
  };
}
