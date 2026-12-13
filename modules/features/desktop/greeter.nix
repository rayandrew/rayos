{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.ray.desktop.greeter.enable = lib.mkEnableOption "the greetd login screen that starts sway";

  config = lib.mkIf config.ray.desktop.greeter.enable {
    assertions = [
      {
        assertion = config.ray.desktop.sway.enable;
        message = "ray.desktop.greeter starts sway, so it needs ray.desktop.sway.";
      }
    ];

    services.greetd = {
      enable = true;
      settings.default_session = {
        command = "${lib.getExe pkgs.tuigreet} --time --remember --cmd sway";
        user = "greeter";
      };
    };
  };
}
