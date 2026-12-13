{ config, lib, ... }:
{
  options.ray.compat.envfs.enable = lib.mkEnableOption "envfs, to fill /usr/bin and /bin for scripts";

  config = lib.mkIf config.ray.compat.envfs.enable {
    services.envfs.enable = true;
  };
}
