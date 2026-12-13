{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.ray.storage.unlock;
  inherit (config.ray.storage) disks;
  user = config.ray.user.name;
  command = "/run/current-system/sw/bin/ray-unlock";
  home = "/home/${user}";
  homeMount = "${utils.escapeSystemdPath home}.mount";

  parents = [ "rpool/private" ] ++ lib.optional (disks.dataDisk != null) "dpool/private";

  ray-unlock = pkgs.writeShellApplication {
    name = "ray-unlock";
    runtimeInputs = [
      config.boot.zfs.package
      config.systemd.package
    ];
    text = ''
      IFS= read -r pass
      parents=(${lib.escapeShellArgs parents})
      for ds in "''${parents[@]}"; do
        # A separate assignment, so a missing pool stops the script under errexit.
        status=$(zfs get -H -o value keystatus "$ds")
        if [ "$status" = unavailable ]; then
          printf '%s\n' "$pass" | zfs load-key "$ds"
        fi
      done
      zfs mount -a
      systemctl start ray-unlocked.target
    '';
  };

  homeDataset = "rpool/safe/home/${user}";

  # Opens the home with the login password from stdin, for a session that logged in
  # without it, such as SSH with a key.
  ray-home-open = pkgs.writeShellApplication {
    name = "ray-home-open";
    runtimeInputs = [ config.boot.zfs.package ];
    text = ''
      IFS= read -r pass
      status=$(zfs get -H -o value keystatus ${homeDataset})
      if [ "$status" = unavailable ]; then
        printf '%s\n' "$pass" | zfs load-key ${homeDataset}
      fi
      mounted=$(zfs get -H -o value mounted ${homeDataset})
      if [ "$mounted" = no ]; then
        zfs mount ${homeDataset}
      fi
    '';
  };

  gated = {
    wantedBy = lib.mkForce [ "ray-unlocked.target" ];
    unitConfig.ConditionPathIsMountPoint = "/var/lib/incus";
  };
in
{
  options.ray.storage.unlock.enable = lib.mkEnableOption ''
    locked private data: ray-unlock opens the private datasets and starts
    ray-unlocked.target, and the login password opens the user's home
  '';

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = disks.enable;
            message = "ray.storage.unlock opens the datasets of ray.storage.disks, so it needs it.";
          }
        ];

        environment.systemPackages = [
          ray-unlock
          ray-home-open
        ];
        systemd.targets.ray-unlocked.description = "Private datasets are unlocked";

        # `just unlock` and `just home` pipe a secret over SSH, so sudo cannot ask for a password.
        security.sudo.extraRules = [
          {
            users = [ user ];
            commands = [
              {
                inherit command;
                options = [ "NOPASSWD" ];
              }
              {
                command = "/run/current-system/sw/bin/ray-home-open";
                options = [ "NOPASSWD" ];
              }
            ];
          }
        ];

        # pam_zfs_key mounts only for the first session it counts. A session without the
        # password, such as an SSH key or runuser, counts too and blocks the mount for good.
        # So only password logins and password changes use it.
        security.pam.zfs.homes = "rpool/safe/home";
        security.pam.services =
          lib.genAttrs
            [
              "login"
              "greetd"
              "passwd"
            ]
            (_: {
              zfs = true;
            });
        # Activate home-manager when the home mount appears, whichever session comes first,
        # and never into the locked mount point.
        systemd.services."home-manager-${user}" = {
          wantedBy = lib.mkForce [ homeMount ];
          before = lib.mkForce [ ];
          after = [ homeMount ];
          unitConfig.ConditionPathIsMountPoint = home;
        };

        # A login without the password, such as an SSH key, cannot open the home.
        # Close the empty mount point, so such a session cannot write private files there.
        users.users.${user}.createHome = lib.mkForce false;
        systemd.services.ray-close-home = {
          description = "Close the mount point of the locked home";
          wantedBy = [ "multi-user.target" ];
          after = [ "local-fs.target" ];
          before = [ "systemd-user-sessions.service" ];
          serviceConfig = {
            Type = "oneshot";
            PrivateMounts = true;
          };
          path = [ pkgs.util-linux ];
          # Work on the directory under the home mount, so a login that mounts the home
          # while this runs, such as during a switch, is never touched.
          script = ''
            under=/run/ray-close-home
            mkdir -p "$under"
            mount --bind ${dirOf home} "$under"
            mkdir -p "$under/${baseNameOf home}"
            chown root:root "$under/${baseNameOf home}"
            chmod 0000 "$under/${baseNameOf home}"
          '';
        };
      }

      (lib.mkIf config.virtualisation.incus.enable {
        systemd.services = {
          incus = gated;
          incus-startup = gated;
          incus-preseed = gated;
          incus-user.unitConfig.ConditionPathIsMountPoint = "/var/lib/incus";
        };
        systemd.sockets = {
          incus = gated;
          incus-user = gated;
        };
      })
    ]
  );
}
