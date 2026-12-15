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

  # rpool must unlock. A pool on another disk may be gone, and the rest still opens without it.
  extraParents =
    lib.optional (disks.dataDisk != null) "dpool/private"
    ++ lib.optional (disks.boxDisk != null) "boxpool/private";

  ray-unlock = pkgs.writeShellApplication {
    name = "ray-unlock";
    runtimeInputs = [
      config.boot.zfs.package
      config.systemd.package
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      IFS= read -r pass
      parents=(rpool/private)
      extra=(${lib.escapeShellArgs extraParents})
      for ds in "''${extra[@]}"; do
        if zpool list -H -o name "''${ds%%/*}" >/dev/null 2>&1; then
          parents+=("$ds")
        else
          logger -t ray-unlock -p daemon.err "pool ''${ds%%/*} is missing, so $ds stays locked"
          echo "ray-unlock: pool ''${ds%%/*} is missing, so $ds stays locked." >&2
        fi
      done
      for ds in "''${parents[@]}"; do
        # A separate assignment, so a missing rpool stops the script under errexit.
        status=$(zfs get -H -o value keystatus "$ds")
        if [ "$status" = unavailable ]; then
          # sudo lets this run without a password, so slow down a guess.
          if ! printf '%s\n' "$pass" | zfs load-key "$ds"; then
            logger -t ray-unlock -p auth.warning "wrong passphrase for $ds"
            sleep 3
            exit 1
          fi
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
    runtimeInputs = [
      config.boot.zfs.package
      pkgs.coreutils
      pkgs.util-linux
    ];
    text = ''
      IFS= read -r pass
      status=$(zfs get -H -o value keystatus ${homeDataset})
      if [ "$status" = unavailable ]; then
        # sudo lets this run without a password, so slow down a guess.
        if ! printf '%s\n' "$pass" | zfs load-key ${homeDataset}; then
          logger -t ray-home-open -p auth.warning "wrong password for ${user}"
          sleep 3
          exit 1
        fi
      fi
      mounted=$(zfs get -H -o value mounted ${homeDataset})
      if [ "$mounted" = no ]; then
        zfs mount ${homeDataset}
      fi
    '';
  };

  hashFile = config.users.users.${user}.hashedPasswordFile;
  passwdCommand = "/run/current-system/sw/bin/ray-passwd";

  # Changes the login password in its three places: the key of the home, the hash file that
  # sets /etc/shadow at each boot and the live /etc/shadow. A rerun after a crash finishes.
  ray-passwd = pkgs.writeShellApplication {
    name = "ray-passwd";
    runtimeInputs = [
      config.boot.zfs.package
      pkgs.coreutils
      pkgs.mkpasswd
      pkgs.shadow
      pkgs.util-linux
    ];
    text = ''
      ds=${homeDataset}
      hash_file=${toString hashFile}

      die() {
        printf 'ray-passwd: %s\n' "$*" >&2
        exit 1
      }

      exec 9>/run/ray-passwd.lock
      flock 9

      old=""
      new=""
      if [ "$#" -eq 1 ] && [ "$1" = --stdin ]; then
        IFS= read -r old || true
        IFS= read -r new || true
      elif [ "$#" -eq 0 ] && [ -t 0 ]; then
        IFS= read -rsp 'Old password: ' old
        echo >&2
        IFS= read -rsp 'New password: ' new
        echo >&2
        IFS= read -rsp 'New password again: ' again
        echo >&2
        [ "$new" = "$again" ] || die "the two new passwords differ. Nothing changed."
        unset again
      else
        die "usage: sudo ray-passwd, or two lines (old, new) on stdin with --stdin"
      fi
      if [ -z "$old" ] || [ -z "$new" ]; then
        die "the old and the new password must not be empty."
      fi

      [ "$(zfs get -H -o value keyformat "$ds")" = passphrase ] ||
        die "$ds has no passphrase key, so the login password does not open it."

      key_takes() {
        printf '%s\n' "$1" | zfs load-key -n "$ds" >/dev/null 2>&1
      }

      [ "''${#new}" -ge 8 ] || die "the new password needs 8 characters or more. Nothing changed."
      [ "$new" != "$old" ] || die "the new password is the same as the old one. Nothing changed."

      # A run that stopped after the key change still has the old hash file, so finish it.
      if key_takes "$new"; then
        echo "The home key already takes the new password. I finish the other steps." >&2
      else
        if ! key_takes "$old"; then
          logger -t ray-passwd -p auth.warning "wrong old password for ${user}"
          sleep 3
          die "the old password does not open $ds. Nothing changed.
      If your home key takes another password than your login, run ray-passwd again
      and give the password of the home key as the old one."
        fi

        if [ "$(zfs get -H -o value keystatus "$ds")" = unavailable ]; then
          # Written first and kept in /run, so a rerun after a crash still locks the key again.
          touch /run/ray-passwd.loaded
          printf '%s\n' "$old" | zfs load-key "$ds"
        fi
        printf '%s\n' "$new" | zfs change-key -o keyformat=passphrase -o keylocation=prompt "$ds"
      fi

      dir=$(dirname "$hash_file")
      mkdir -p "$dir"
      tmp=$(mktemp -p "$dir" .ray-passwd.XXXXXX)
      trap 'rm -f "$tmp"' EXIT
      printf '%s\n' "$new" | mkpasswd -m yescrypt -s >"$tmp"
      [ -s "$tmp" ] || die "mkpasswd wrote no hash. A rerun with the same passwords finishes the change."
      sync "$tmp"
      mv -f "$tmp" "$hash_file"
      sync "$dir"
      printf '%s:%s\n' ${user} "$(cat "$hash_file")" | chpasswd -e
      unset old new

      if [ -e /run/ray-passwd.loaded ]; then
        # A home that a login opened meanwhile stays open. A failed unload keeps the mark for a rerun.
        if [ "$(zfs get -H -o value mounted "$ds")" = yes ] ||
          [ "$(zfs get -H -o value keystatus "$ds")" = unavailable ]; then
          rm -f /run/ray-passwd.loaded
        elif zfs unload-key "$ds"; then
          rm -f /run/ray-passwd.loaded
        else
          logger -t ray-passwd -p auth.warning "the home key of ${user} stays loaded"
          echo "ray-passwd: the home key stays loaded. A rerun tries to lock it again." >&2
        fi
      fi

      logger -t ray-passwd -p auth.notice "changed the login password of ${user}"
      echo "Done. The passphrase of the private data (ray-unlock) did not change." >&2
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
          {
            assertion = hashFile != null && lib.hasPrefix "/persist/" (toString hashFile);
            message = "ray.storage.unlock needs users.users.${user}.hashedPasswordFile under /persist, so ray-passwd can change it.";
          }
        ];

        environment.systemPackages = [
          ray-unlock
          ray-home-open
          ray-passwd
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
              {
                command = passwdCommand;
                options = [ "NOPASSWD" ];
              }
            ];
          }
        ];

        # pam_zfs_key mounts only for the first session it counts. A session without the
        # password, such as an SSH key or runuser, counts too and blocks the mount for good.
        # So only password logins use it.
        security.pam.zfs.homes = "rpool/safe/home";
        security.pam.services = lib.mkMerge [
          (lib.genAttrs [ "login" "greetd" ] (_: {
            zfs = true;
          }))
          {
            # Plain passwd changes only /etc/shadow, which the next boot resets.
            passwd.rules.password =
              let
                unixOrder = config.security.pam.services.passwd.rules.password.unix.order;
              in
              {
                ray-other-user = {
                  order = unixOrder - 30;
                  control = "[success=2 default=ignore]";
                  modulePath = "${config.security.pam.package}/lib/security/pam_succeed_if.so";
                  args = [
                    "quiet"
                    "user"
                    "!="
                    user
                  ];
                };
                ray-passwd-hint = {
                  order = unixOrder - 20;
                  control = "optional";
                  modulePath = "${config.security.pam.package}/lib/security/pam_echo.so";
                  args = [ "Use sudo ray-passwd. It changes the home key and the password file too." ];
                };
                ray-passwd-deny = {
                  order = unixOrder - 10;
                  control = "requisite";
                  modulePath = "${config.security.pam.package}/lib/security/pam_deny.so";
                };
              };
          }
        ];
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
