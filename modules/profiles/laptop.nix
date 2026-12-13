{ config, lib, ... }:
{
  options.ray.profiles.laptop.enable =
    lib.mkEnableOption "the laptop profile: desktop, battery care and compat";

  config = lib.mkIf config.ray.profiles.laptop.enable {
    ray = {
      hardware.battery.enable = lib.mkDefault true;
      hardware.firmware.enable = lib.mkDefault true;
      hardware.intelGraphics.enable = lib.mkDefault true;
      desktop.sway.enable = lib.mkDefault true;
      desktop.greeter.enable = lib.mkDefault true;
      apps.terminal.enable = lib.mkDefault true;
      compat.nixLd.enable = lib.mkDefault true;
      compat.envfs.enable = lib.mkDefault true;
      compat.appimage.enable = lib.mkDefault true;
      compat.distrobox.enable = lib.mkDefault true;
      network.tailscale.enable = lib.mkDefault true;
      network.networkManager.enable = lib.mkDefault true;
      network.ssh.enable = lib.mkDefault true;
    };
  };
}
