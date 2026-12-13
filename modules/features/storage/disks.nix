{ config, lib, ... }:
let
  cfg = config.ray.storage.disks;
  user = config.ray.user.name;

  # Datasets that stay locked at boot. NixOS must not mount them, ray-unlock and pam do.
  lockedMounts = [
    "/home/${user}"
    "/var/lib/incus"
  ]
  ++ lib.optional (cfg.dataDisk != null) "/srv/shared";
in
{
  options.ray.storage.disks = {
    enable = lib.mkEnableOption "the ray ZFS disk layout made with disko";
    systemDisk = lib.mkOption {
      type = lib.types.str;
      example = "/dev/disk/by-id/nvme-Example_SSD_1TB_SERIAL";
      description = "Disk for the system pool rpool. disko wipes it.";
    };
    dataDisk = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Disk for the data pool dpool, or null for none. disko wipes it.";
    };
    privateKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "/tmp/ray-private.key";
      description = "File with the passphrase of the private datasets, read only at install time.";
    };
    homeKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "/tmp/ray-home.key";
      description = "File with the user's login password, read only at install time to encrypt the home.";
    };
  };

  config = lib.mkIf cfg.enable {
    ray.hardware.zfs.enable = true;

    boot.loader.systemd-boot.enable = true;
    # Keys load after boot, by ray-unlock or at login, so boot never waits for one.
    boot.zfs.requestEncryptionCredentials = false;

    fileSystems =
      lib.genAttrs lockedMounts (_: {
        enable = lib.mkForce false;
      })
      // {
        "/persist".neededForBoot = true;
      };

    # The home dataset must belong to the user, so its uid is fixed before install.
    users.users.${user}.uid = lib.mkDefault 1000;

    disko.devices = import ./_layout.nix {
      inherit lib user;
      inherit (cfg)
        systemDisk
        dataDisk
        privateKeyFile
        homeKeyFile
        ;
    };
  };
}
