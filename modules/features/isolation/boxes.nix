{
  config,
  lib,
  pkgs,
  rayInputs,
  ...
}:
let
  iso = config.ray.isolation;
  legacy = iso.agentBox;
  boxes = lib.filterAttrs (_: box: box.enable) iso.boxes;
  bridge = "raybox0";
  gateway = lib.head (lib.splitString "/" iso.boxSubnet);
  esc = lib.escapeShellArg;
  bit = b: if b then "1" else "0";
  str = b: if b then "true" else "false";
  incus = config.virtualisation.incus.package;

  # import-tree skips paths with a leading _, so the guest files are imported here.
  guestTypes = import ./_guest/options.nix { inherit lib; };
  inherit (guestTypes) kinds;
  render = import ./_guest/render.nix { inherit pkgs lib; };
  evalNixos = import ./_guest/nixos.nix {
    inherit pkgs lib;
    servicesModule = rayInputs.self.nixosModules.services;
  };

  kindOf = box: if box.os == null then null else lib.head (lib.attrNames box.os);
  volumeName = v: "ray-vol-${v}";
  ifSet = v: d: if v == null then d else v;

  # A box with no `os` keeps the old setup script, with the old defaults.
  oldDefaults = box: rec {
    image = ifSet box.image "images:debian/13";
    user = ifSet box.user "agent";
    packageManager = ifSet box.packageManager (
      if lib.hasInfix "fedora" image then
        "dnf"
      else if lib.hasInfix "archlinux" image then
        "pacman"
      else
        "apt"
    );
    docker = box.docker.enable != false;
    t3 = {
      enable = box.t3.enable != false;
      port = ifSet box.t3.port 3773;
      channel = ifSet box.t3.channel "stable";
    };
    packages = ifSet box.packages [ ];
    extraSetup = ifSet box.extraSetup "";
    setup =
      if box.setupFile != null then
        builtins.readFile box.setupFile
      else
        ifSet box.setup (builtins.readFile ./_box-setup.sh);
    userInstalls = lib.filterAttrs (_: c: c != null) (
      {
        claude = "curl -fsSL https://claude.ai/install.sh | bash";
        codex = "npm install -g --prefix ~/.local @openai/codex";
      }
      // box.userInstalls
    );
  };

  # Devuan has no tailscale package, so it comes from Tailscale's own apt source.
  tailscaleSource = {
    uri = "https://pkgs.tailscale.com/stable/debian";
    suites = [ "trixie" ];
    components = [ "main" ];
    tag = null;
    key = {
      url = "https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg";
      sha256 = "0fgvy4lc5rl48a36fxqjvq2f3cx1kj00p69giq5wd6164b7xl0ry";
      filename = null;
      fingerprint = null;
    };
  };

  # The normalized guest that render.bundle reads: the box's own lists plus what rayos needs.
  guestOf =
    name: box: kind: c:
    let
      k = kinds.${kind};
      systemd = k.init == "systemd";
      # systemd kinds get Tailscale from the features step, the others as a package and a service.
      tailscale = box.tailscale.enable && !systemd;
      f = c.features;
      implicit = [
        "ca-certificates"
        "sudo"
      ]
      ++ lib.optional (kind == "alpine" || kind == "void") "shadow"
      ++ lib.optionals (c.tools != { }) [
        "bash"
        "curl"
      ]
      ++ lib.optional tailscale "tailscale";
      named = map (p: p.name) c.packages;
      extra = lib.filter (n: !lib.elem n named) (lib.unique implicit);
    in
    {
      inherit kind;
      inherit (k) pm init;
      inherit (c)
        user
        prune
        groups
        users
        tools
        ;
      files = {
        # Login shells find what user installs put in ~/.local/bin, such as the coding agents.
        "/etc/profile.d/ray-box.sh" = {
          text = ''
            case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH=$HOME/.local/bin:$PATH ;; esac
          '';
          source = null;
          mode = "0644";
          user = "root";
          group = "root";
          # A box that ran the old setup script already has this file.
          replaceExisting = true;
        };
      }
      // c.files;
      packages =
        c.packages
        ++ map (n: {
          name = n;
          version = null;
          hold = false;
        }) extra;
      sources =
        lib.optionalAttrs (tailscale && kind == "devuan") { tailscale = tailscaleSource; } // c.sources;
      services =
        lib.optionalAttrs tailscale {
          tailscaled = {
            # The node key lives on the home volume, so a rebuild keeps the same tailnet node.
            command = [
              "/usr/sbin/tailscaled"
              "--statedir=/home/.ray/tailscale"
            ];
            user = "root";
            group = null;
            environment = { };
            environmentFile = null;
            workingDirectory = null;
            restart = if k.init == "sysvinit" then "no" else "always";
          };
        }
        // c.services;
      setup =
        lib.optionalString (systemd && (box.tailscale.enable || f.docker || f.t3.enable || f.devTools))
          ''
            set -euo pipefail
            export RAY_BOX_NAME=${esc name}
            export RAY_BOX_USER=${esc c.user}
            export RAY_BOX_PACKAGE_MANAGER=${k.pm}
            export RAY_BOX_TAILSCALE=${bit box.tailscale.enable}
            export RAY_BOX_DOCKER=${bit f.docker}
            export RAY_BOX_T3=${bit f.t3.enable}
            export RAY_BOX_T3_PORT=${toString f.t3.port}
            export RAY_BOX_T3_CHANNEL=${f.t3.channel}
            export RAY_BOX_DEV_TOOLS=${bit f.devTools}
            export RAY_BOX_CONVERGE=1
            ${builtins.readFile ./_box-prelude.sh}
            ${builtins.readFile ./_box-setup.sh}
          '';
    };

  # What the host needs to know about a box, from `os` or from the old options.
  resolve =
    name: box:
    let
      kind = kindOf box;
      c = box.os.${kind};
      old = oldDefaults box;
    in
    if kind == null then
      {
        inherit kind;
        inherit (old) image t3 docker;
        init = "systemd";
      }
    else if kind == "nixos" then
      let
        sys = evalNixos name box.tailscale.enable c;
        v = sys.config.virtualisation;
      in
      {
        inherit kind sys;
        image = "ray-${name}";
        init = "systemd";
        docker = v.docker.enable || v.podman.enable;
        t3 = {
          enable = false;
          port = 3773;
        };
        inherit (c) secrets;
      }
    else
      {
        inherit kind;
        inherit (c) image;
        inherit (kinds.${kind}) init;
        inherit (c.features) docker t3;
        bundle = render.bundle name (guestOf name box kind c);
      };

  # All IPv4 outside 0/8, 10/8, 100.64/10 (Tailscale), 127/8, 169.254/16, 172.16/12, 192.168/16
  # and 224/3, made with Python's ipaddress.address_exclude.
  # Allow rules only: a drop rule beats any allow, so a drop of 10/8 would also stop
  # DNS and DHCP to the box's own gateway.
  public = [
    "1.0.0.0/8"
    "2.0.0.0/7"
    "4.0.0.0/6"
    "8.0.0.0/7"
    "11.0.0.0/8"
    "12.0.0.0/6"
    "16.0.0.0/4"
    "32.0.0.0/3"
    "64.0.0.0/3"
    "96.0.0.0/6"
    "100.0.0.0/10"
    "100.128.0.0/9"
    "101.0.0.0/8"
    "102.0.0.0/7"
    "104.0.0.0/5"
    "112.0.0.0/5"
    "120.0.0.0/6"
    "124.0.0.0/7"
    "126.0.0.0/8"
    "128.0.0.0/3"
    "160.0.0.0/5"
    "168.0.0.0/8"
    "169.0.0.0/9"
    "169.128.0.0/10"
    "169.192.0.0/11"
    "169.224.0.0/12"
    "169.240.0.0/13"
    "169.248.0.0/14"
    "169.252.0.0/15"
    "169.255.0.0/16"
    "170.0.0.0/7"
    "172.0.0.0/12"
    "172.32.0.0/11"
    "172.64.0.0/10"
    "172.128.0.0/9"
    "173.0.0.0/8"
    "174.0.0.0/7"
    "176.0.0.0/4"
    "192.0.0.0/9"
    "192.128.0.0/11"
    "192.160.0.0/13"
    "192.169.0.0/16"
    "192.170.0.0/15"
    "192.172.0.0/14"
    "192.176.0.0/12"
    "192.192.0.0/10"
    "193.0.0.0/8"
    "194.0.0.0/7"
    "196.0.0.0/6"
    "200.0.0.0/5"
    "208.0.0.0/4"
  ];

  networkJson = pkgs.writeText "ray-network.json" (
    builtins.toJSON {
      config = {
        "ipv4.address" = iso.boxSubnet;
        "ipv4.nat" = "true";
        "ipv6.address" = "none";
        # Boxes get no host or sibling names from the bridge DNS.
        "dns.include_hosts" = "false";
        "dns.mode" = "none";
        # dns.mode=none still lets a box register its DHCP host name.
        "raw.dnsmasq" = "dhcp-ignore-names";
      };
    }
  );

  aclJson =
    name: r:
    pkgs.writeText "ray-box-${name}-acl.json" (
      builtins.toJSON {
        description = "the ${name} box: internet only, every new connection logged";
        egress = [
          {
            action = "allow";
            destination = lib.concatStringsSep "," public;
            state = "logged";
          }
          {
            action = "allow";
            destination = "${gateway}/32";
            protocol = "udp";
            destination_port = "53,67";
            state = "enabled";
          }
          {
            action = "allow";
            destination = "${gateway}/32";
            protocol = "tcp";
            destination_port = "53";
            state = "enabled";
          }
          {
            action = "allow";
            destination = "255.255.255.255/32";
            protocol = "udp";
            destination_port = "67";
            state = "enabled";
          }
        ];
        ingress = [
          {
            action = "allow";
            source = "${gateway}/32";
            protocol = "udp";
            source_port = "67";
            destination_port = "68";
            state = "enabled";
          }
        ]
        ++ lib.optional r.t3.enable {
          action = "allow";
          source = "${gateway}/32";
          protocol = "tcp";
          destination_port = toString r.t3.port;
          state = "logged";
        };
      }
    );

  profileJson =
    name: box: r:
    pkgs.writeText "ray-box-${name}-profile.json" (
      builtins.toJSON {
        description = "the ${name} box";
        config = {
          "limits.cpu" = toString box.cpus;
          "limits.memory" = box.memory;
          # The service starts the box after it applies the walls.
          "boot.autostart" = "false";
        }
        # Docker in the box needs these, and they widen what the box can do, so only with Docker.
        // lib.optionalAttrs r.docker {
          "security.nesting" = "true";
          "security.syscalls.intercept.mknod" = "true";
          "security.syscalls.intercept.setxattr" = "true";
        };
        devices =
          lib.mapAttrs' (
            n: s:
            lib.nameValuePair "share-${n}" (
              {
                type = "disk";
                inherit (s) path;
                readonly = str s.readOnly;
              }
              // (
                if s.source != null then
                  {
                    inherit (s) source;
                  }
                  // lib.optionalAttrs s.shift { shift = "true"; }
                else
                  {
                    pool = "default";
                    source = volumeName s.volume;
                  }
              )
            )
          ) box.shares
          // lib.optionalAttrs (r.kind == "nixos") {
            # NixOS keeps its state here, such as the uids in /var/lib/nixos, so a rebuild keeps it.
            state = {
              type = "disk";
              path = "/var/lib";
              pool = "default";
              source = "${name}-state";
            };
          }
          // lib.optionalAttrs (r.secrets or { } != { }) {
            secrets = {
              type = "disk";
              # The guest binds it to /run/ray-secrets. See _guest/nixos.nix.
              path = "/.ray-secrets";
              source = "/run/ray-box/${name}/secrets";
              readonly = "true";
            };
          }
          // {
            root = {
              type = "disk";
              path = "/";
              pool = "default";
            };
            # The only place that survives ray-box rebuild.
            home = {
              type = "disk";
              path = "/home";
              pool = "default";
              source = "${name}-home";
            };
            # Tailscale in the box.
            tun = {
              type = "unix-char";
              path = "/dev/net/tun";
            };
            eth0 = {
              type = "nic";
              name = "eth0";
              network = bridge;
              "security.acls" = "ray-box-${name}";
              "security.acls.default.egress.action" = "drop";
              "security.acls.default.egress.logged" = "true";
              "security.acls.default.ingress.action" = "drop";
              "security.acls.default.ingress.logged" = "true";
              "security.ipv4_filtering" = "true";
              "security.ipv6_filtering" = "true";
              "security.port_isolation" = "true";
            };
          };
      }
    );

  userInstall =
    name: command:
    let
      hash = builtins.hashString "sha256" command;
      eof = "RAY_BOX_EOF_${lib.substring 0 12 hash}";
    in
    ''
      ray_install_file=$(mktemp)
      cat >"$ray_install_file" <<'${eof}'
      ${command}
      ${eof}
      ray_user_install ${esc name} ${hash} "$ray_install_file" || ray_box_failed=1
      rm -f "$ray_install_file"
    '';

  setupText =
    name: box:
    let
      o = oldDefaults box;
    in
    ''
      #!/bin/bash
      set -euo pipefail
      export RAY_BOX_NAME=${esc name}
      export RAY_BOX_USER=${esc o.user}
      export RAY_BOX_PACKAGE_MANAGER=${esc o.packageManager}
      export RAY_BOX_TAILSCALE=${bit box.tailscale.enable}
      export RAY_BOX_DOCKER=${bit o.docker}
      export RAY_BOX_T3=${bit o.t3.enable}
      export RAY_BOX_T3_PORT=${toString o.t3.port}
      export RAY_BOX_T3_CHANNEL=${o.t3.channel}
      export RAY_BOX_DEV_TOOLS=1
      export RAY_BOX_CONVERGE=0
      ${builtins.readFile ./_box-prelude.sh}
      ${o.setup}
      ray_pkg_install ${lib.escapeShellArgs o.packages}
      ${o.extraSetup}
      # A failed user install leaves the others to run, then fails the setup so it runs again.
      ray_box_failed=0
    ''
    + lib.concatStrings (lib.mapAttrsToList userInstall o.userInstalls)
    + ''
      exit "$ray_box_failed"
    '';

  # Imports the first image of an os.nixos box, at create and at rebuild. The host builds the
  # image with its own system, so each change of the box config also packs a new squashfs.
  nixosImage =
    name: r:
    let
      build = r.sys.config.system.build;
    in
    pkgs.writeShellScript "ray-box-${name}-image" ''
      set -euo pipefail
      ${incus}/bin/incus image delete ${r.image} 2>/dev/null || true
      ${incus}/bin/incus image import ${build.metadata}/tarball/*.tar.xz ${build.squashfs}/*.squashfs --alias ${r.image}
    '';

  ray-box = pkgs.writeShellApplication {
    name = "ray-box";
    runtimeInputs = [
      incus
      pkgs.systemd
    ];
    text = ''
      usage() {
        echo "usage: ray-box rebuild [box]    replace a box's root disk with a fresh image, keep /home" >&2
        echo "       ray-box rollback [box]   switch an os.nixos box back to its previous system" >&2
        echo "boxes: ${lib.concatStringsSep " " (lib.attrNames boxes)}" >&2
      }
      cmd=''${1-}
      case $cmd in rebuild | rollback) ;; *) usage; exit 2 ;; esac
      name=''${2-}
      if [ -z "$name" ]; then
        ${
          if lib.length (lib.attrNames boxes) == 1 then
            "name=${esc (lib.head (lib.attrNames boxes))}"
          else
            "usage; exit 2"
        }
      fi
      prepare=
      kind=
      case $name in
        ${lib.concatStrings (
          lib.mapAttrsToList (
            n: box:
            let
              r = resolve n box;
            in
            ''
              ${esc n}) image=${esc r.image} kind=${esc (ifSet r.kind "")} ${
                lib.optionalString (r.kind == "nixos") "prepare=${nixosImage n r}"
              } ;;
            ''
          ) boxes
        )}
        *) echo "ray-box: no box $name" >&2; usage; exit 2 ;;
      esac
      if [ "$(id -u)" != 0 ]; then
        echo "ray-box: run as root" >&2
        exit 1
      fi
      if [ "$cmd" = rollback ]; then
        if [ "$kind" != nixos ]; then
          echo "ray-box: rollback works only on an os.nixos box" >&2
          exit 2
        fi
        incus exec "$name" -- /run/current-system/sw/bin/nix-env -p /nix/var/nix/profiles/system --rollback
        incus exec "$name" -- /nix/var/nix/profiles/system/bin/switch-to-configuration switch
        echo "ray-box: $name runs its previous system until the next host rebuild"
        exit 0
      fi
      systemctl stop "ray-$name-box.service"
      incus stop --force "$name" 2>/dev/null || true
      if [ -n "$prepare" ]; then
        "$prepare"
      fi
      incus rebuild "$image" "$name" --force
      incus config set "$name" user.ray.setup-hash=
      systemctl restart "ray-$name-box.service"
      echo "ray-box: setup runs now, follow it with: journalctl -fu ray-$name-box"
    '';
  };

  after = if config.ray.storage.unlock.enable then "ray-unlocked.target" else "multi-user.target";
  locked = lib.mkIf config.ray.storage.unlock.enable "/var/lib/incus";

  # Waits for the box's init to finish its boot, so the setup does not race the boot.
  bootWait =
    name: init:
    if init == "systemd" then
      ''
        # Early in the boot systemctl cannot reach systemd yet, so ask again.
        # A degraded box still gets its setup.
        for _ in $(seq 120); do
          state=$(incus exec ${name} -- systemctl is-system-running --wait 2>/dev/null || true)
          case $state in running | degraded) break ;; esac
          sleep 1
        done
      ''
    else
      # OpenRC, runit and sysvinit have no "boot done" signal, so wait for the network from DHCP.
      ''
        for _ in $(seq 120); do
          incus exec ${name} -- awk '$2 == "00000000" { f = 1 } END { exit !f }' /proc/net/route && break
          sleep 1
        done
      '';

  # Brings the box in line with its config, after the box is up.
  applyStep =
    name: box: r:
    let
      setupHash = builtins.hashString "sha256" box.script;
      setupFile = pkgs.writeText "ray-box-${name}-setup.sh" box.script;
      dir = "/var/lib/ray-box";
      top = r.sys.config.system.build.toplevel;
      sw = "/run/current-system/sw/bin";
    in
    if r.kind == null then
      ''
        if [ "$(incus config get ${name} user.ray.setup-hash)" != ${setupHash} ]; then
          incus file push ${setupFile} ${name}/root/ray-setup.sh
          # The unit limit stops only the host client, so the box gets its own limit.
          incus exec ${name} -- timeout -k 1m 55m bash /root/ray-setup.sh
          # Only after a full run, so a failed setup runs again at the next start.
          incus config set ${name} user.ray.setup-hash=${setupHash}
        fi
      ''
    else if r.kind == "nixos" then
      ''
        # The mark, not the profile, so a failed switch runs again and a rollback holds until the config changes.
        if [ "$(incus config get ${name} user.ray.setup-hash)" != ${top} ]; then
          work=$(mktemp -d)
          trap 'rm -rf "$work"' EXIT
          nix-store --query --requisites ${top} >"$work/all"
          incus file push "$work/all" ${name}/run/ray-closure
          # Only the paths the box lacks go over the wire.
          incus exec ${name} -- ${sw}/sh -c 'while read -r p; do [ -e "$p" ] || echo "$p"; done </run/ray-closure' >"$work/missing"
          if [ -s "$work/missing" ]; then
            # shellcheck disable=SC2046
            nix-store --export $(cat "$work/missing") | incus exec ${name} -- ${sw}/nix-store --import >/dev/null
          fi
          incus exec ${name} -- ${sw}/nix-env -p /nix/var/nix/profiles/system --set ${top}
          incus exec ${name} -- ${top}/bin/switch-to-configuration switch
          incus config set ${name} user.ray.setup-hash=${top}
        fi
      ''
    else
      ''
        if [ "$(incus config get ${name} user.ray.setup-hash)" != ${r.bundle} ]; then
          incus exec ${name} -- sh -c 'rm -rf ${dir}/incoming && mkdir -p ${dir}/incoming'
          incus file push -r ${r.bundle} ${name}${dir}/incoming/
          incus exec ${name} -- sh -c 'rm -rf ${dir}/bundle && mv ${dir}/incoming/* ${dir}/bundle && rmdir ${dir}/incoming'
          # The unit limit stops only the host client, so the box gets its own limit.
          incus exec ${name} -- timeout 3300 sh ${dir}/bundle/converge.sh ${dir}/bundle full
          # Only after a full run, so a failed converge runs again at the next start.
          incus config set ${name} user.ray.setup-hash=${r.bundle}
        fi
      '';

  boxService =
    name: box:
    let
      r = resolve name box;
      volumes = lib.unique (lib.filter (v: v != null) (lib.mapAttrsToList (_: s: s.volume) box.shares));
    in
    lib.nameValuePair "ray-${name}-box" {
      description = "Create, start and set up the ${name} box";
      # With locked private data, the box starts only after the unlock.
      wantedBy = [ after ];
      after = [ "ray-box-network.service" ];
      requires = [ "ray-box-network.service" ];
      unitConfig.ConditionPathIsMountPoint = locked;
      path = [
        incus
        pkgs.coreutils
        pkgs.findutils
        pkgs.gnugrep
      ]
      ++ lib.optional (r.kind == "nixos") config.nix.package;
      serviceConfig = {
        # The first setup takes long, so ray-unlock and boot must not wait for it.
        Type = "exec";
        RuntimeMaxSec = "1h";
        # Try again later, such as when the network was down at the first image download.
        Restart = "on-failure";
        RestartSec = "5min";
      };
      script = ''
        set -euo pipefail
        incus network acl show ray-box-${name} >/dev/null 2>&1 || incus network acl create ray-box-${name}
        incus network acl edit ray-box-${name} < ${aclJson name r}
        incus storage volume show default ${name}-home >/dev/null 2>&1 \
          || incus storage volume create default ${name}-home
        ${lib.optionalString (r.kind == "nixos") ''
          incus storage volume show default ${name}-state >/dev/null 2>&1 \
            || incus storage volume create default ${name}-state
        ''}
        ${lib.concatMapStrings (
          v:
          let
            size = iso.volumes.${v}.size;
          in
          ''
            # Two boxes can share a volume, so a create that loses the race is fine.
            incus storage volume show default ${volumeName v} >/dev/null 2>&1 \
              || incus storage volume create default ${volumeName v} ${
                lib.optionalString (size != null) "size=${esc size}"
              } \
              || incus storage volume show default ${volumeName v} >/dev/null
          ''
        ) volumes}
        ${lib.optionalString (r.secrets or { } != { }) ''
          # Incus checks that the folder exists when the profile or the box gets it. The files come after.
          install -d -m 0755 /run/ray-box/${name}
          install -d -m 0500 /run/ray-box/${name}/secrets
        ''}
        incus profile show ray-${name} >/dev/null 2>&1 || incus profile create ray-${name}
        incus profile edit ray-${name} < ${profileJson name box r}
        # The one ACL of the single agent box, before each box had its own. It fails while in use.
        incus network acl delete ray-box 2>/dev/null || true

        ${lib.optionalString (r.kind == "nixos") ''
          if ! incus info ${name} >/dev/null 2>&1; then
            ${nixosImage name r}
          fi
        ''}
        # The first image download waits for the network here, not in boot or ray-unlock.
        for _ in $(seq 30); do
          incus info ${name} >/dev/null 2>&1 && break
          incus init ${esc r.image} ${name} --profile ray-${name} || sleep 10
        done
        incus info ${name} >/dev/null
        ${lib.optionalString (r.secrets or { } != { }) ''
          # Secrets go in before the box starts, owned by root in the box, so its services find them at boot.
          # Which key holds the map depends on the box's state, such as right after a rebuild.
          owner=$(
            for k in volatile.idmap.next volatile.idmap.current volatile.last_state.idmap; do
              incus config get ${name} "$k"
            done | grep -o '"Hostid":[0-9]*' | head -1 | cut -d: -f2 || true
          )
          if [ -z "$owner" ]; then
            echo "ray-box: no uid map for ${name}, so its secrets have no owner" >&2
            exit 1
          fi
          install -d -m 0500 -o "$owner" -g "$owner" /run/ray-box/${name}/secrets
          # Each file goes in by a rename, and old names go only after all new files are in,
          # because a running box reads this folder through its mount.
          ${lib.concatStrings (
            lib.mapAttrsToList (s: src: ''
              install -m 0400 -o "$owner" -g "$owner" ${esc src} /run/ray-box/${name}/secrets/.${s}.new
              mv -f /run/ray-box/${name}/secrets/.${s}.new /run/ray-box/${name}/secrets/${s}
            '') r.secrets
          )}
          find /run/ray-box/${name}/secrets -mindepth 1 -maxdepth 1 ${
            lib.concatMapStringsSep " " (s: "! -name ${esc s}") (lib.attrNames r.secrets)
          } -delete
        ''}
        incus start ${name} 2>/dev/null || true
        for _ in $(seq 60); do
          incus exec ${name} -- true 2>/dev/null && break
          sleep 1
        done
        ${bootWait name r.init}
        # Fails the unit when the box never came up.
        incus exec ${name} -- true

        ${applyStep name box r}
      '';
    };

  # The daily check puts back edited files and stopped services. It installs and upgrades nothing.
  driftUnits =
    name: box:
    lib.optionalAttrs
      (
        let
          k = kindOf box;
        in
        k != null && k != "nixos"
      )
      {
        services."ray-${name}-box-drift" = {
          description = "Repair files and services in the ${name} box";
          after = [ "ray-${name}-box.service" ];
          path = [ incus ];
          serviceConfig.Type = "oneshot";
          script = ''
            [ "$(incus list ${name} -c s -f csv)" = RUNNING ] || exit 0
            incus exec ${name} -- sh /var/lib/ray-box/bundle/converge.sh /var/lib/ray-box/bundle drift
          '';
        };
        timers."ray-${name}-box-drift" = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "daily";
            RandomizedDelaySec = "1h";
            Persistent = true;
          };
        };
      };

  # An option of a box with no `os`. Null means the old default.
  oldOption =
    type: description:
    lib.mkOption {
      type = lib.types.nullOr type;
      default = null;
      description = "${description} Only for a box with no `os`; use `os.<kind>` instead.";
    };

  boxModule =
    { name, config, ... }:
    {
      options = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether to run this box.";
        };
        os = lib.mkOption {
          type = lib.types.nullOr guestTypes.os;
          default = null;
          example = lib.literalExpression ''
            {
              alpine = {
                packages = [ "git" ];
                services.web = {
                  command = [ "/usr/bin/python3" "-m" "http.server" "8080" ];
                  user = "agent";
                };
              };
            }
          '';
          description = ''
            What runs in the box, as exactly one kind: ${lib.concatStringsSep ", " (lib.attrNames kinds)} or nixos.
            Every kind but nixos takes the same packages, users, files and services, and rayos brings the box in line with them.
            nixos takes NixOS modules, which the host builds and switches the box to.
            With no `os`, the box runs the old setup script on Debian.
          '';
        };
        shares = lib.mkOption {
          type = lib.types.attrsOf guestTypes.share;
          default = { };
          example = {
            data = {
              source = "/srv/data";
              path = "/data";
            };
          };
          description = "Host folders or volumes mounted in the box, read-only unless `readOnly` is off.";
        };
        cpus = lib.mkOption {
          type = lib.types.ints.positive;
          default = 4;
        };
        memory = lib.mkOption {
          type = lib.types.str;
          default = "8GiB";
        };
        tailscale.enable = lib.mkEnableOption "Tailscale in the box, with its state on the home volume" // {
          default = true;
        };
        image = oldOption lib.types.str "Image for the first start and for ray-box rebuild. Default `images:debian/13`.";
        user = oldOption lib.types.str "Login user in the box, uid 1000, with sudo. Default `agent`.";
        docker.enable = oldOption lib.types.bool "Docker in the box. Default on.";
        t3 = {
          enable = oldOption lib.types.bool "The T3 Code server in the box. Default on.";
          port = oldOption lib.types.port "The T3 port, the one port the host may open in the box. Default 3773.";
          channel = oldOption guestTypes.t3Channel "${guestTypes.t3ChannelText} Default stable.";
        };
        packageManager = oldOption (lib.types.enum [
          "apt"
          "dnf"
          "pacman"
        ]) "Package manager in the box. Default from the image.";
        packages = oldOption (lib.types.listOf lib.types.str) "Distro packages that the setup installs as root.";
        userInstalls = lib.mkOption {
          type = lib.types.attrsOf (lib.types.nullOr lib.types.lines);
          default = { };
          description = ''
            Bash scripts that run as the box user, after the rest of the setup, in name order.
            Each one runs again only when its text changes. Set claude or codex to null to drop it.
            Only for a box with no `os`; use `os.<kind>.tools` instead.
          '';
        };
        extraSetup = oldOption lib.types.lines "Bash that runs as root after the setup and the packages.";
        # A string, not lines, so two values fail the build instead of joining.
        setup = oldOption lib.types.str "Bash that replaces the default setup. It must be safe to run again.";
        setupFile = oldOption lib.types.path "A file for `setup`.";
        script = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          internal = true;
          description = "The whole script that the host runs in a box with no `os`.";
        };
        bundle = lib.mkOption {
          type = lib.types.nullOr lib.types.package;
          readOnly = true;
          internal = true;
          description = "The bundle that converge reads in an os.<kind> box other than nixos.";
        };
      };
      config = {
        script = setupText name config;
        bundle = (resolve name config).bundle or null;
      };
    };

  # The options of the single agent box, which now forward to ray.isolation.boxes.
  legacyOption =
    type:
    lib.mkOption {
      type = lib.types.nullOr type;
      default = null;
      visible = false;
    };

  # Host paths a share must not expose, and folders it must not sit inside.
  dangerous = [
    "/boot"
    "/dev"
    "/etc"
    "/nix/var"
    "/proc"
    "/root"
    "/run"
    "/sys"
    "/var/lib/incus"
  ];
  # Guest mounts and folders of rayos that a share must not cover.
  ownedPaths = [
    "/var/lib/ray-box"
    "/.ray-secrets"
    "/run/ray-secrets"
    "/nix"
  ];
  reservedPaths = [
    "/home"
    "/var/lib"
  ]
  ++ ownedPaths;
  safeSource =
    src:
    let
      s = lib.removeSuffix "/" src;
    in
    s != ""
    && lib.hasPrefix "/" src
    && !(lib.hasInfix "//" src)
    && !(lib.hasInfix "/../" "${s}/")
    && !(lib.hasInfix "/./" "${s}/")
    && lib.all (d: !(d == s || lib.hasPrefix "${s}/" d || lib.hasPrefix "${d}/" s)) dangerous;

  namePat = "[a-z_][a-z0-9_-]*";
  matches = re: s: builtins.match re s != null;
  noBreak = s: !(lib.hasInfix "\n" s || lib.hasInfix "\t" s);

  # Checks of an os.<kind> box that the option types cannot make.
  guestAssertions =
    name: _box: kind: c:
    let
      k = kinds.${kind};
      at = "ray.isolation.boxes.${name}.os.${kind}";
      check = assertion: message: {
        inherit assertion;
        message = "${at}: ${message}";
      };
      uids = lib.filter (u: u != null) (lib.mapAttrsToList (_: u: u.uid) c.users);
    in
    [
      (check (
        lib.all (p: p.version == null) c.packages
        || lib.elem k.pm [
          "apt"
          "apk"
          "dnf"
        ]
      ) "a package `version` needs apt, apk or dnf. On ${k.pm} use `hold`.")
      (check (
        lib.all (p: !p.hold) c.packages
        || lib.elem k.pm [
          "apt"
          "dnf"
          "pacman"
          "xbps"
        ]
      ) "`hold` needs apt, dnf, pacman or xbps. On apk pin a `version`.")
      (check (lib.all (
        p: matches "[A-Za-z0-9][A-Za-z0-9+._@-]*" p.name
      ) c.packages) "a package name has a character that is not allowed.")
      (check (
        k.init == "systemd" || !(c.features.docker || c.features.t3.enable || c.features.devTools)
      ) "`features` other than `codingAgents` need a systemd kind: debian, ubuntu, fedora or arch.")
      (check (
        k.init != "sysvinit" || lib.all (s: s.restart == "no") (lib.attrValues c.services)
      ) "sysvinit has no supervisor, so a service needs `restart = \"no\"`.")
      (check (lib.all (n: matches "[a-z0-9][a-z0-9_-]*" n) (
        lib.attrNames c.services
      )) "a service name needs lowercase letters, digits, dashes and underscores.")
      (check
        (lib.all (
          s:
          lib.hasPrefix "/" (lib.head s.command)
          && lib.all noBreak s.command
          && lib.all (matches "[A-Za-z_][A-Za-z0-9_]*") (lib.attrNames s.environment)
          && lib.all noBreak (lib.attrValues s.environment)
        ) (lib.attrValues c.services))
        "a service command starts with an absolute path, and no argument or environment value has a line break or a tab."
      )
      (check (lib.all noBreak (
        lib.concatMap (p: lib.optional (p.version != null) p.version) c.packages
        ++ lib.concatMap (
          u:
          [ u.shell ]
          ++ u.extraGroups
          ++ lib.filter (x: x != null) [
            u.group
            u.home
          ]
        ) (lib.attrValues c.users)
        ++ lib.concatMap (f: [
          f.user
          f.group
        ]) (lib.attrValues c.files)
        ++ lib.concatMap (
          s:
          [ s.user ]
          ++ lib.filter (x: x != null) [
            s.group
            s.environmentFile
            s.workingDirectory
          ]
        ) (lib.attrValues c.services)
        ++ lib.concatMap (
          s:
          [ s.uri ]
          ++ s.suites
          ++ s.components
          ++ lib.filter (x: x != null) [
            s.tag
            (s.key.filename or null)
            (s.key.fingerprint or null)
          ]
        ) (lib.attrValues c.sources)
        ++ lib.mapAttrsToList (_: t: t.user) c.tools
      )) "a version, user, group, shell, path or source field has a line break or a tab.")
      (check (lib.all (u: u.home == null || !(lib.hasInfix "'" u.home)) (
        lib.attrValues c.users
      )) "a user home has a single quote.")
      (check (lib.all (matches namePat) (
        [ c.user ] ++ lib.attrNames c.users ++ lib.attrNames c.groups
      )) "a user or group name needs a lowercase login name.")
      (check (lib.length uids == lib.length (lib.unique uids)) "two users have the same uid.")
      (check (lib.all (matches "[A-Za-z0-9][A-Za-z0-9_-]*") (lib.attrNames c.tools)) "a tool name needs letters, digits, dashes and underscores.")
      (check (lib.all (
        p: matches "/[^\t\n]*" p && !(lib.hasInfix "/../" "${p}/") && !(lib.hasPrefix "/var/lib/ray-box" p)
      ) (lib.attrNames c.files)) "a file path is absolute, has no `..` and is not in /var/lib/ray-box.")
      (check (lib.all (f: (f.text == null) != (f.source == null)) (
        lib.attrValues c.files
      )) "a file needs `text` or `source`, not both.")
      (check (lib.all (s: s.key != null) (lib.attrValues c.sources)) "a source needs a signing `key`.")
      (check (lib.all (n: matches "[a-z0-9][a-z0-9_-]*" n) (
        lib.attrNames c.sources
      )) "a source name needs lowercase letters, digits, dashes and underscores.")
      (check (
        k.pm != "apt" || lib.all (s: s.suites != [ ]) (lib.attrValues c.sources)
      ) "an apt source needs `suites`.")
      (check (
        !(lib.elem k.pm [
          "apk"
          "xbps"
        ])
        || lib.all (s: s.key == null || s.key.filename != null) (lib.attrValues c.sources)
      ) "an ${k.pm} source key needs `filename`.")
      (check (lib.all (
        s:
        s.key == null
        || (
          (s.key.filename == null || matches "[A-Za-z0-9][A-Za-z0-9@:._+-]*" s.key.filename)
          && (s.key.fingerprint == null || matches "[0-9A-Fa-f]+" s.key.fingerprint)
        )
      ) (lib.attrValues c.sources)) "a key `filename` is a plain file name and a `fingerprint` is hex.")
      (check (
        let
          ids = lib.concatMap (
            s:
            map
              (id: {
                inherit id;
                inherit (s.key) sha256;
              })
              (
                lib.optionals (s.key != null) (
                  lib.optional (s.key.filename != null) "file:${s.key.filename}"
                  ++ lib.optional (s.key.fingerprint != null) "fpr:${lib.toUpper s.key.fingerprint}"
                )
              )
          ) (lib.attrValues c.sources);
        in
        lib.all (a: lib.all (b: a.id != b.id || a.sha256 == b.sha256) ids) ids
      ) "two sources name the same key `filename` or `fingerprint` with different `sha256`.")
    ];
in
{
  options.ray.isolation = {
    boxes = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule boxModule);
      default = { };
      description = ''
        Incus system containers walled off from the host, the LAN and each other.
        Each box reaches only the internet, and the host reaches only its T3 port.
        A box removed from this set keeps its container and home volume.
        Delete them with `incus delete --force <name>`, `incus storage volume delete default <name>-home`,
        `incus profile delete ray-<name>` and `incus network acl delete ray-box-<name>`.
      '';
    };
    volumes = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.size = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "50GiB";
            description = "Size limit. It needs a storage pool with quotas, such as ZFS, not a dir pool.";
          };
        }
      );
      default = { };
      description = ''
        Incus volumes that boxes mount with `shares.<name>.volume`. Two boxes can share one.
        A volume survives ray-box rebuild and the removal of a box.
      '';
    };
    boxSubnet = lib.mkOption {
      type = lib.types.str;
      default = "10.177.0.1/24";
      description = "Gateway address and prefix of the bridge that every box shares.";
    };
    agentBox = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        visible = false;
      };
      name = legacyOption lib.types.str;
      image = legacyOption lib.types.str;
      subnet = legacyOption lib.types.str;
      cpus = legacyOption lib.types.ints.positive;
      memory = legacyOption lib.types.str;
      t3Port = legacyOption lib.types.port;
      setup = legacyOption lib.types.str;
    };
  };

  config = lib.mkMerge [
    (lib.mkIf legacy.enable {
      warnings = [
        "ray.isolation.agentBox is renamed to ray.isolation.boxes.<name>, and agentBox.subnet to ray.isolation.boxSubnet."
      ];
      ray.isolation.boxes.${if legacy.name == null then "agent" else legacy.name} =
        lib.filterAttrs (_: v: v != null) {
          inherit (legacy)
            image
            cpus
            memory
            setup
            ;
        }
        // lib.optionalAttrs (legacy.t3Port != null) { t3.port = legacy.t3Port; };
      ray.isolation.boxSubnet = lib.mkIf (legacy.subnet != null) legacy.subnet;
    })

    (lib.mkIf (boxes != { }) {
      assertions = [
        {
          assertion = iso.incus.enable;
          message = "ray.isolation.boxes needs ray.isolation.incus.";
        }
      ]
      ++ lib.concatLists (
        lib.mapAttrsToList (
          name: box:
          let
            kind = kindOf box;
            at = "ray.isolation.boxes.${name}";
            oldSet = lib.filter (n: box.${n} != null) [
              "image"
              "user"
              "packageManager"
              "packages"
              "extraSetup"
              "setup"
              "setupFile"
            ];
          in
          [
            {
              assertion =
                matches "[a-z][a-z0-9-]*" name
                && matches namePat (oldDefaults box).user
                && lib.all (matches "[A-Za-z0-9][A-Za-z0-9_-]*") (lib.attrNames box.userInstalls);
              message = "${at}: a box name needs lowercase letters, digits and dashes, the user a lowercase login name, and a user install name letters, digits, dashes and underscores.";
            }
            {
              assertion =
                kind == null
                || (
                  oldSet == [ ]
                  && box.userInstalls == { }
                  && box.docker.enable == null
                  && box.t3.enable == null
                  && box.t3.port == null
                  && box.t3.channel == null
                );
              message = "${at}: `os` replaces image, user, packages, packageManager, setup, setupFile, extraSetup, userInstalls, docker and t3. Set them under os.${toString kind} instead.";
            }
            {
              assertion = box.setup == null || box.setupFile == null;
              message = "${at}: set `setup` or `setupFile`, not both.";
            }
          ]
          ++ lib.concatLists (
            lib.mapAttrsToList (
              sn: s:
              let
                sat = "${at}.shares.${sn}";
              in
              [
                {
                  assertion = (s.source == null) != (s.volume == null);
                  message = "${sat}: set `source` or `volume`, not both.";
                }
                {
                  assertion = s.volume == null || iso.volumes ? ${s.volume};
                  message = "${sat}: no volume ${toString s.volume} in ray.isolation.volumes.";
                }
                {
                  assertion = !s.shift || s.source != null;
                  message = "${sat}: `shift` works only on a host folder, not on a volume.";
                }
                {
                  assertion = s.source == null || safeSource s.source;
                  message = "${sat}: ${toString s.source} is not a folder a box may mount. Pick a folder outside ${lib.concatStringsSep ", " dangerous}.";
                }
                {
                  assertion =
                    matches "/[^\t\n]*" s.path
                    && s.path != "/"
                    && !(lib.hasInfix "//" s.path)
                    && !(lib.hasInfix "/../" "${s.path}/")
                    && !(lib.hasInfix "/./" "${s.path}/")
                    && matches "[a-z0-9][a-z0-9_-]*" sn;
                  message = "${sat}: `path` is absolute and not /, and a share name needs lowercase letters, digits, dashes and underscores.";
                }
                {
                  assertion =
                    let
                      p = lib.removeSuffix "/" s.path;
                    in
                    lib.all (r: !(r == p || lib.hasPrefix "${p}/" r)) reservedPaths
                    && lib.all (r: !(lib.hasPrefix "${r}/" p)) ownedPaths;
                  message = "${sat}: `path` would hide a folder that the box needs: ${lib.concatStringsSep ", " reservedPaths}.";
                }
              ]
            ) box.shares
          )
          ++ lib.optionals (kind != null && kind != "nixos") (guestAssertions name box kind box.os.${kind})
          ++ lib.optional (kind == "nixos") {
            assertion = lib.all (matches "[A-Za-z0-9][A-Za-z0-9_.-]*") (lib.attrNames box.os.nixos.secrets);
            message = "${at}.os.nixos.secrets: a secret name needs letters, digits, dots, dashes and underscores.";
          }
        ) boxes
      );

      warnings = lib.concatLists (
        lib.mapAttrsToList (
          name: box:
          lib.optional
            (
              kindOf box == null
              && (
                lib.any (n: box.${n} != null) [
                  "image"
                  "user"
                  "packageManager"
                  "packages"
                  "extraSetup"
                  "setup"
                  "setupFile"
                ]
                || box.userInstalls != { }
                || box.docker.enable != null
                || box.t3.enable != null
                || box.t3.port != null
                || box.t3.channel != null
              )
            )
            "ray.isolation.boxes.${name} uses the old box options. They keep working, but os.<kind> replaces them."
        ) boxes
      );

      environment.systemPackages = [ ray-box ];

      # The NixOS incus module loads br_netfilter. With a NIC ACL the bridge
      # conntrack and the inet conntrack then both track DHCP and drop it.
      # Side effect: the host firewall no longer sees traffic inside any bridge.
      boot.kernel.sysctl = {
        "net.bridge.bridge-nf-call-iptables" = lib.mkDefault 0;
        "net.bridge.bridge-nf-call-ip6tables" = lib.mkDefault 0;
        "net.bridge.bridge-nf-call-arptables" = lib.mkDefault 0;
      };

      # Incus answers DHCP and DNS on the box bridge. Nothing else on the host is open to a box,
      # also not a port that the host opens on all interfaces or a public address of the host.
      networking.nftables.tables.ray-box = {
        family = "inet";
        content = ''
          chain input {
            type filter hook input priority filter - 1; policy accept;
            iifname "${bridge}" ct state established,related accept
            iifname "${bridge}" ip daddr ${gateway} udp dport { 53, 67 } accept
            iifname "${bridge}" ip daddr 255.255.255.255 udp dport 67 accept
            iifname "${bridge}" ip daddr ${gateway} tcp dport 53 accept
            iifname "${bridge}" drop
          }
        '';
      };

      networking.firewall.interfaces.${bridge} = {
        allowedTCPPorts = [ 53 ];
        allowedUDPPorts = [
          53
          67
        ];
      };

      systemd = lib.mkMerge (
        lib.mapAttrsToList driftUnits boxes
        ++ [
          {
            # The bridge that every box shares, set up once before the boxes.
            services = lib.mapAttrs' boxService boxes // {
              ray-box-network = {
                description = "Create the bridge of the ray boxes";
                wantedBy = [ after ];
                after = [
                  "incus.service"
                  "incus-preseed.service"
                ];
                wants = [ "incus-preseed.service" ];
                requires = [ "incus.service" ];
                unitConfig.ConditionPathIsMountPoint = locked;
                path = [ incus ];
                serviceConfig = {
                  Type = "oneshot";
                  RemainAfterExit = true;
                };
                script = ''
                  set -euo pipefail
                  incus network show ${bridge} >/dev/null 2>&1 \
                    || incus network create ${bridge} ipv4.address=${esc iso.boxSubnet} ipv4.nat=true ipv6.address=none
                  incus network edit ${bridge} < ${networkJson}
                '';
              };
            };
          }
        ]
      );
    })
  ];
}
