{ config, lib, ... }:
{
  options.ray.desktop.sway.enable = lib.mkEnableOption "the sway Wayland desktop";

  config = lib.mkIf config.ray.desktop.sway.enable {
    programs.sway = {
      enable = true;
      wrapperFeatures.gtk = true;
    };

    home-manager.users.${config.ray.user.name}.wayland.windowManager.sway = {
      enable = true;
      # The system sway from programs.sway runs the session.
      package = null;
      checkConfig = false;
      config = {
        modifier = "Mod4";
        terminal = lib.mkIf config.ray.apps.terminal.enable "foot";
      };
    };
  };
}
