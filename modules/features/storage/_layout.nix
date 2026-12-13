# The ray disk layout as plain disko devices, shared by ray.storage.disks and the install test.
{
  lib,
  user,
  systemDisk,
  dataDisk,
  privateKeyFile,
  homeKeyFile,
}:
let
  fs = mountpoint: extra: {
    type = "zfs_fs";
    inherit mountpoint;
    options = {
      inherit mountpoint;
    }
    // extra;
  };
  legacyFs = mountpoint: {
    type = "zfs_fs";
    inherit mountpoint;
    options.mountpoint = "legacy";
  };
  encryptedParent = keyFile: {
    type = "zfs_fs";
    options = {
      mountpoint = "none";
      canmount = "off";
      encryption = "aes-256-gcm";
      keyformat = "passphrase";
      keylocation = "file://${keyFile}";
    };
  };

  pool = {
    type = "zpool";
    options.ashift = "12";
    rootFsOptions = {
      mountpoint = "none";
      canmount = "off";
      compression = "zstd";
      acltype = "posixacl";
      xattr = "sa";
      dnodesize = "auto";
      relatime = "on";
    };
  };

  zfsPartition = name: {
    size = "100%";
    content = {
      type = "zfs";
      pool = name;
    };
  };

in
{
  disk = {
    system = {
      type = "disk";
      device = systemDisk;
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          zfs = zfsPartition "rpool";
        };
      };
    };
  }
  // lib.optionalAttrs (dataDisk != null) {
    data = {
      type = "disk";
      device = dataDisk;
      content = {
        type = "gpt";
        partitions.zfs = zfsPartition "dpool";
      };
    };
  };

  zpool = {
    rpool = pool // {
      datasets = {
        "local/root" = legacyFs "/" // {
          postCreateHook = ''
            zfs list -t snapshot -H -o name | grep -qx rpool/local/root@blank \
              || zfs snapshot rpool/local/root@blank
          '';
        };
        "local/nix" = legacyFs "/nix";
        "safe/persist" = legacyFs "/persist";
        "safe/home" = legacyFs "/home";
        # The install step gives this dataset to the user after disko mounts it.
        "safe/home/${user}" = fs "/home/${user}" {
          encryption = "aes-256-gcm";
          keyformat = "passphrase";
          keylocation = "file://${homeKeyFile}";
        };
        private = encryptedParent privateKeyFile;
        "private/incus" = fs "/var/lib/incus" { };
      };
    };
  }
  // lib.optionalAttrs (dataDisk != null) {
    dpool = pool // {
      datasets = {
        private = encryptedParent privateKeyFile;
        "private/shared" = fs "/srv/shared" { };
        cache = legacyFs "/var/cache/ray";
      };
    };
  };
}
