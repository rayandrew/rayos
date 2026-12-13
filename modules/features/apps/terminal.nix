{
  config,
  lib,
  pkgs,
  pkgsUnstable,
  ...
}:
let
  cfg = config.ray.apps.terminal;
  pkgSet = if cfg.channel == "stable" then pkgs else pkgsUnstable;
in
{
  options.ray.apps.terminal = {
    enable = lib.mkEnableOption "the foot terminal";
    channel = lib.mkOption {
      type = lib.types.enum [
        "stable"
        "unstable"
      ];
      default = "unstable";
      description = "Package set that foot comes from.";
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${config.ray.user.name}.programs.foot = {
      enable = true;
      package = pkgSet.foot;
    };
  };
}
