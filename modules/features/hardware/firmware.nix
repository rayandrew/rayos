{ config, lib, ... }:
{
  options.ray.hardware.firmware.enable = lib.mkEnableOption "redistributable firmware and fwupd";

  config = lib.mkIf config.ray.hardware.firmware.enable {
    hardware.enableRedistributableFirmware = true;
    services.fwupd.enable = true;
  };
}
