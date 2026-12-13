{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.ray.hardware.intelGraphics.enable = lib.mkEnableOption "Intel graphics with video decode";

  config = lib.mkIf config.ray.hardware.intelGraphics.enable {
    hardware.graphics = {
      enable = true;
      extraPackages = [ pkgs.intel-media-driver ];
    };
    environment.sessionVariables.LIBVA_DRIVER_NAME = "iHD";
  };
}
