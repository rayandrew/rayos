{ config, lib, ... }:
let
  cfg = config.ray.hardware.battery;
  dir = "/sys/class/power_supply/${cfg.name}";
  percent = lib.types.ints.between 0 100;
in
{
  options.ray.hardware.battery = {
    enable = lib.mkEnableOption "battery charge limits";
    name = lib.mkOption {
      type = lib.types.str;
      default = "BAT0";
      description = "Battery name under /sys/class/power_supply.";
    };
    start = lib.mkOption {
      type = percent;
      default = 40;
      description = "Start to charge below this percent.";
    };
    stop = lib.mkOption {
      type = percent;
      default = 80;
      description = "Stop charging at this percent.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.start < cfg.stop;
        message = "ray.hardware.battery.start must be below ray.hardware.battery.stop.";
      }
    ];

    systemd.services.ray-battery-limit = {
      description = "Set battery charge limits";
      wantedBy = [ "multi-user.target" ];
      # Type simple, so boot does not wait while the driver adds the files late.
      serviceConfig.Type = "simple";
      script = ''
        [ -e ${dir}/charge_control_end_threshold ] || echo "waiting for ${cfg.name} charge limit files"
        for _ in $(seq 60); do
          [ -e ${dir}/charge_control_end_threshold ] && break
          sleep 1
        done
        if [ ! -e ${dir}/charge_control_end_threshold ]; then
          echo "${cfg.name} has no charge limit files, nothing to set"
          exit 0
        fi
        # The driver refuses a start above the end, so clear the start first.
        echo 0 > ${dir}/charge_control_start_threshold
        echo ${toString cfg.stop} > ${dir}/charge_control_end_threshold
        echo ${toString cfg.start} > ${dir}/charge_control_start_threshold
      '';
    };
  };
}
