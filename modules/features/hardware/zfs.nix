{ config, lib, ... }:
let
  cfg = config.ray.hardware.zfs;
in
{
  options.ray.hardware.zfs = {
    enable = lib.mkEnableOption "ZFS";
    arcMaxGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 4;
      description = "Upper limit of the ZFS read cache (ARC) in GiB.";
    };
  };

  config = lib.mkIf cfg.enable {
    boot.supportedFilesystems.zfs = true;
    boot.kernelParams = [ "zfs.zfs_arc_max=${toString (cfg.arcMaxGiB * 1024 * 1024 * 1024)}" ];
    services.zfs.autoScrub.enable = true;
    # A weekly trim, not autotrim, because some SSDs stall on a constant stream of discards.
    services.zfs.trim.enable = true;
  };
}
