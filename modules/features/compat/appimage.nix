{ config, lib, ... }:
{
  options.ray.compat.appimage.enable = lib.mkEnableOption "AppImage support";

  config = lib.mkIf config.ray.compat.appimage.enable {
    programs.appimage = {
      enable = true;
      binfmt = true;
    };
  };
}
