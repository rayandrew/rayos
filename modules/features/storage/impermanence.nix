{ config, lib, ... }:
let
  cfg = config.ray.storage.impermanence;
in
{
  options.ray.storage.impermanence.enable =
    lib.mkEnableOption "a blank root at every boot, with the keep list on /persist";

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.ray.storage.disks.enable;
        message = "ray.storage.impermanence rolls back rpool/local/root, so it needs ray.storage.disks.";
      }
    ];

    boot.initrd.systemd.services.ray-rollback-root = {
      description = "Roll back the root dataset to its blank snapshot";
      wantedBy = [ "initrd.target" ];
      after = [ "zfs-import-rpool.service" ];
      before = [ "sysroot.mount" ];
      unitConfig.DefaultDependencies = false;
      serviceConfig.Type = "oneshot";
      script = "${config.boot.zfs.package}/bin/zfs rollback -r rpool/local/root@blank";
    };

    environment.persistence."/persist" = {
      hideMounts = true;
      directories = [
        "/var/lib/nixos"
        "/var/lib/systemd"
        "/var/log"
        "/var/lib/tailscale"
        "/etc/NetworkManager/system-connections"
      ];
      files = [ "/etc/machine-id" ];
    };

    services.openssh.hostKeys = [
      {
        path = "/persist/etc/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
    ];

    sops.age = {
      keyFile = "/persist/var/lib/sops-nix/key.txt";
      sshKeyPaths = [ ];
    };
    sops.gnupg.sshKeyPaths = [ ];

    # /etc resets at boot, so passwords come from the config.
    users.mutableUsers = false;
  };
}
