{ config, lib, ... }:
{
  options.ray.network.networkManager.enable =
    lib.mkEnableOption "NetworkManager for Wi-Fi and wired links";

  config = lib.mkIf config.ray.network.networkManager.enable {
    networking.networkmanager.enable = true;
    users.users.${config.ray.user.name}.extraGroups = [ "networkmanager" ];
  };
}
