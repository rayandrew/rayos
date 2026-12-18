# Builds the bundle that the host pushes into a non-NixOS box. The converge script in the
# box reads only this bundle, so every choice about the box is made here, in Nix.
{ pkgs, lib }:
let
  esc = lib.escapeShellArg;
  tsv = cols: lib.concatStringsSep "\t" (map toString cols) + "\n";
  bit = b: if b then "1" else "0";
  orDash = v: if v == null || v == "" then "-" else toString v;
  base = "/var/lib/ray-box";

  # One service, written for the box's init. The init runs the env helper, which sets the
  # working folder and the environment the same way on every init, then execs the command.
  renderService =
    init: name: s:
    let
      unit = "ray-${name}";
      dir = "${base}/services/${name}";
      exec = "${base}/bin/ray-box-exec";
      owner = if s.group == null then s.user else "${s.user}:${s.group}";
      always = s.restart == "always";
      log = "/var/log/ray/${name}.log";
      files = {
        systemd = {
          "/etc/systemd/system/${unit}.service" = {
            mode = "0644";
            text = ''
              [Unit]
              Description=ray box service ${name}
              After=network-online.target
              Wants=network-online.target

              [Service]
              User=${s.user}
              ${lib.optionalString (s.group != null) "Group=${s.group}"}
              ExecStart=${exec} ${dir}
              Restart=${if always then "always" else "no"}
              RestartSec=2

              [Install]
              WantedBy=multi-user.target
            '';
          };
        };
        openrc = {
          "/etc/init.d/${unit}" = {
            mode = "0755";
            text = ''
              #!/sbin/openrc-run
              description="ray box service ${name}"
              command=${exec}
              command_args=${dir}
              command_user=${owner}
              output_log=${log}
              error_log=${log}
            ''
            + (
              if always then
                ''
                  supervisor=supervise-daemon
                  respawn_delay=2
                  respawn_max=0
                ''
              else
                ''
                  command_background=true
                  pidfile=/run/${unit}.pid
                ''
            )
            + ''

              depend() {
                need net
              }

              # The service user writes the log, so it must own it.
              start_pre() {
                checkpath -d -m 0755 -o root:root /var/log/ray
                checkpath -f -m 0640 -o ${owner} ${log}
              }
            '';
          };
        };
        runit = {
          "/etc/sv/${unit}/run" = {
            mode = "0755";
            text = ''
              #!/bin/sh
              exec 2>&1
              exec chpst -u ${owner} ${exec} ${dir}
            '';
          };
          "/etc/sv/${unit}/log/run" = {
            mode = "0755";
            text = ''
              #!/bin/sh
              mkdir -p /var/log/ray/${name}
              exec svlogd -tt /var/log/ray/${name}
            '';
          };
        }
        // lib.optionalAttrs (!always) {
          # runsv restarts a service that exits, so a service that must not restart takes itself down.
          # A stop by TERM, such as from sv restart, is no exit of its own, so it does not count.
          "/etc/sv/${unit}/finish" = {
            mode = "0755";
            text = ''
              #!/bin/sh
              [ "$1" = -1 ] && [ "$2" = 15 ] && exit 0
              exec sv down /etc/sv/${unit}
            '';
          };
        };
        sysvinit = {
          "/etc/init.d/${unit}" = {
            mode = "0755";
            text = ''
              #!/bin/sh
              ### BEGIN INIT INFO
              # Provides:          ${unit}
              # Required-Start:    $network $remote_fs
              # Required-Stop:     $network $remote_fs
              # Default-Start:     2 3 4 5
              # Default-Stop:      0 1 6
              # Short-Description: ray box service ${name}
              ### END INIT INFO
              pidfile=/run/${unit}.pid
              case "$1" in
                start)
                  mkdir -p /var/log/ray
                  touch ${log}
                  chown ${owner} ${log}
                  start-stop-daemon --start --quiet --background --make-pidfile --pidfile "$pidfile" \
                    --chuid ${owner} --output ${log} --exec ${exec} -- ${dir}
                  ;;
                stop)
                  start-stop-daemon --stop --quiet --pidfile "$pidfile" --retry 10 --remove-pidfile
                  ;;
                restart)
                  "$0" stop
                  "$0" start
                  ;;
                status)
                  start-stop-daemon --status --pidfile "$pidfile"
                  ;;
                *)
                  echo "usage: $0 {start|stop|restart|status}" >&2
                  exit 2
                  ;;
              esac
            '';
          };
        };
      };
    in
    {
      # What the env helper reads.
      own = {
        "argv" = lib.concatMapStrings (a: a + "\n") s.command;
        "env" = lib.concatStrings (lib.mapAttrsToList (k: v: "${k}=${v}\n") s.environment);
        "envfile" = lib.optionalString (s.environmentFile != null) (s.environmentFile + "\n");
        "cwd" = lib.optionalString (s.workingDirectory != null) (s.workingDirectory + "\n");
      };
      place = files.${init};
    };

  # Bundle entries: relative path -> { text | src; mode }.
  bundle =
    name: g:
    let
      services = lib.mapAttrs (renderService g.init) g.services;
      fileEntries = lib.mapAttrs (
        _: f:
        let
          src = if f.source != null then f.source else pkgs.writeText "ray-box-file" f.text;
        in
        f // { inherit src; }
      ) g.files;
      keyFor =
        sname: k:
        pkgs.fetchurl {
          name = "ray-box-key-${sname}";
          inherit (k) url sha256;
        };
      entries = {
        "env" = {
          text = lib.concatStrings (
            lib.mapAttrsToList (k: v: "${k}=${esc (toString v)}\n") {
              KIND = g.kind;
              PM = g.pm;
              INIT = g.init;
              BOX_NAME = name;
              BOX_USER = g.user;
              PRUNE = bit g.prune;
            }
          );
        };
        "packages.tsv".text = lib.concatMapStrings (
          p:
          tsv [
            p.name
            (orDash p.version)
            (bit p.hold)
          ]
        ) g.packages;
        "groups.tsv".text = lib.concatStrings (
          lib.mapAttrsToList (
            n: gr:
            tsv [
              n
              (orDash gr.gid)
              (bit gr.system)
            ]
          ) g.groups
        );
        "users.tsv".text = lib.concatStrings (
          lib.mapAttrsToList (
            n: u:
            tsv [
              n
              (orDash u.uid)
              (orDash u.group)
              (orDash (lib.concatStringsSep "," u.extraGroups))
              (orDash u.home)
              u.shell
              (bit u.system)
              (bit u.sudo)
            ]
          ) g.users
        );
        "files.tsv".text = lib.concatStrings (
          lib.mapAttrsToList (
            path: f:
            tsv [
              path
              f.mode
              f.user
              f.group
              (bit f.replaceExisting)
              (builtins.hashString "sha256" "${f.src}")
            ]
          ) fileEntries
        );
        "services.tsv".text = lib.concatStrings (
          lib.mapAttrsToList (
            n: s:
            tsv [
              n
              (builtins.hashString "sha256" (builtins.toJSON s))
              g.services.${n}.restart
            ]
          ) services
        );
        "tools.tsv".text = lib.concatStrings (
          lib.mapAttrsToList (
            n: t:
            tsv [
              n
              t.user
              (builtins.hashString "sha256" "${t.version}\n${t.install}")
            ]
          ) g.tools
        );
        "features.sh".text = g.setup;
        "bin/ray-box-exec" = {
          src = ./env-exec.sh;
          mode = "0755";
        };
        "converge.sh" = {
          src = ./converge.sh;
          mode = "0755";
        };
        "lib/users.sh".src = ./users.sh;
        "lib/keys.sh".src = ./keys.sh;
        "lib/pm/${g.pm}.sh".src = ./pm + "/${g.pm}.sh";
        "lib/init/${g.init}.sh".src = ./init + "/${g.init}.sh";
      }
      // lib.mapAttrs' (
        _path: f: lib.nameValuePair "files/${builtins.hashString "sha256" "${f.src}"}" { inherit (f) src; }
      ) fileEntries
      // lib.concatMapAttrs (
        n: s:
        lib.mapAttrs' (f: text: lib.nameValuePair "services/${n}/own/${f}" { inherit text; }) s.own
        // {
          "services/${n}/place.tsv".text = lib.concatStrings (
            lib.mapAttrsToList (
              dest: e:
              tsv [
                (builtins.hashString "sha256" e.text)
                dest
                e.mode
              ]
            ) s.place
          );
        }
        // lib.mapAttrs' (
          _: e:
          lib.nameValuePair "services/${n}/place/${builtins.hashString "sha256" e.text}" { inherit (e) text; }
        ) s.place
      ) services
      // lib.concatMapAttrs (n: t: {
        "tools/${n}.sh".text = t.install;
      }) g.tools
      // lib.concatMapAttrs (
        n: s:
        {
          "sources/${n}/meta".text = tsv [
            s.uri
            (orDash (lib.concatStringsSep " " s.suites))
            (orDash (lib.concatStringsSep " " s.components))
            (orDash s.tag)
            (orDash (if s.key == null then null else s.key.filename))
            (orDash (if s.key == null then null else s.key.fingerprint))
          ];
        }
        // lib.optionalAttrs (s.key != null) {
          "sources/${n}/key".src = keyFor n s.key;
        }
      ) g.sources;

      copy =
        rel: e:
        let
          src = e.src or (pkgs.writeText "ray-box-entry" e.text);
        in
        ''
          install -D -m ${e.mode or "0644"} ${src} "$out"/${esc rel}
        '';
    in
    pkgs.runCommand "ray-box-${name}-bundle" { } (
      ''
        mkdir -p "$out"
      ''
      + lib.concatStrings (lib.mapAttrsToList copy entries)
    );
in
{
  inherit bundle renderService;
}
