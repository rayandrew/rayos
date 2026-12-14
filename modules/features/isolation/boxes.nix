{
  config,
  lib,
  pkgs,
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
    name: box:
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
        ++ lib.optional box.t3.enable {
          action = "allow";
          source = "${gateway}/32";
          protocol = "tcp";
          destination_port = toString box.t3.port;
          state = "logged";
        };
      }
    );

  profileJson =
    name: box:
    pkgs.writeText "ray-box-${name}-profile.json" (
      builtins.toJSON {
        description = "the ${name} box";
        config = {
          "limits.cpu" = toString box.cpus;
          "limits.memory" = box.memory;
          # The service starts the box after it applies the walls.
          "boot.autostart" = "false";
          # Docker in the box.
          "security.nesting" = "true";
          "security.syscalls.intercept.mknod" = "true";
          "security.syscalls.intercept.setxattr" = "true";
        };
        devices = {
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
    ''
      #!/bin/bash
      set -euo pipefail
      export RAY_BOX_NAME=${esc name}
      export RAY_BOX_USER=${esc box.user}
      export RAY_BOX_PACKAGE_MANAGER=${esc box.packageManager}
      export RAY_BOX_TAILSCALE=${bit box.tailscale.enable}
      export RAY_BOX_DOCKER=${bit box.docker.enable}
      export RAY_BOX_T3=${bit box.t3.enable}
      export RAY_BOX_T3_PORT=${toString box.t3.port}
      ${builtins.readFile ./_box-prelude.sh}
      ${box.setup}
      ray_pkg_install ${lib.escapeShellArgs box.packages}
      ${box.extraSetup}
      # A failed user install leaves the others to run, then fails the setup so it runs again.
      ray_box_failed=0
    ''
    + lib.concatStrings (
      lib.mapAttrsToList userInstall (lib.filterAttrs (_: c: c != null) box.userInstalls)
    )
    + ''
      exit "$ray_box_failed"
    '';

  ray-box = pkgs.writeShellApplication {
    name = "ray-box";
    runtimeInputs = [
      config.virtualisation.incus.package
      pkgs.systemd
    ];
    text = ''
      usage() {
        echo "usage: ray-box rebuild [box]    replace a box's root disk with a fresh image, keep /home" >&2
        echo "boxes: ${lib.concatStringsSep " " (lib.attrNames boxes)}" >&2
      }
      [ "''${1-}" = rebuild ] || { usage; exit 2; }
      name=''${2-}
      if [ -z "$name" ]; then
        ${
          if lib.length (lib.attrNames boxes) == 1 then
            "name=${esc (lib.head (lib.attrNames boxes))}"
          else
            "usage; exit 2"
        }
      fi
      case $name in
        ${lib.concatStrings (
          lib.mapAttrsToList (n: box: ''
            ${esc n}) image=${esc box.image} ;;
          '') boxes
        )}
        *) echo "ray-box: no box $name" >&2; usage; exit 2 ;;
      esac
      if [ "$(id -u)" != 0 ]; then
        echo "ray-box: run as root" >&2
        exit 1
      fi
      systemctl stop "ray-$name-box.service"
      incus stop --force "$name" 2>/dev/null || true
      incus rebuild "$image" "$name" --force
      incus config set "$name" user.ray.setup-hash=
      systemctl restart "ray-$name-box.service"
      echo "ray-box: setup runs now, follow it with: journalctl -fu ray-$name-box"
    '';
  };

  after = if config.ray.storage.unlock.enable then "ray-unlocked.target" else "multi-user.target";
  locked = lib.mkIf config.ray.storage.unlock.enable "/var/lib/incus";

  boxService =
    name: box:
    let
      setupFile = pkgs.writeText "ray-box-${name}-setup.sh" box.script;
      setupHash = builtins.hashString "sha256" box.script;
    in
    lib.nameValuePair "ray-${name}-box" {
      description = "Create, start and set up the ${name} box";
      # With locked private data, the box starts only after the unlock.
      wantedBy = [ after ];
      after = [ "ray-box-network.service" ];
      requires = [ "ray-box-network.service" ];
      unitConfig.ConditionPathIsMountPoint = locked;
      path = [ config.virtualisation.incus.package ];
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
        incus network acl edit ray-box-${name} < ${aclJson name box}
        incus storage volume show default ${name}-home >/dev/null 2>&1 \
          || incus storage volume create default ${name}-home
        incus profile show ray-${name} >/dev/null 2>&1 || incus profile create ray-${name}
        incus profile edit ray-${name} < ${profileJson name box}
        # The one ACL of the single agent box, before each box had its own. It fails while in use.
        incus network acl delete ray-box 2>/dev/null || true

        # The first image download waits for the network here, not in boot or ray-unlock.
        for _ in $(seq 30); do
          incus info ${name} >/dev/null 2>&1 && break
          incus init ${esc box.image} ${name} --profile ray-${name} || sleep 10
        done
        incus info ${name} >/dev/null
        incus start ${name} 2>/dev/null || true
        for _ in $(seq 60); do
          incus exec ${name} -- true 2>/dev/null && break
          sleep 1
        done
        # Exec can fail while the box still boots, so wait for its boot to end.
        # A degraded box still gets its setup, so the exit code does not count.
        incus exec ${name} -- systemctl is-system-running --wait >/dev/null || true
        # Fails the unit when the box never came up.
        incus exec ${name} -- true

        if [ "$(incus config get ${name} user.ray.setup-hash)" != ${setupHash} ]; then
          incus file push ${setupFile} ${name}/root/ray-setup.sh
          # The unit limit stops only the host client, so the box gets its own limit.
          incus exec ${name} -- timeout -k 1m 55m bash /root/ray-setup.sh
          # Only after a full run, so a failed setup runs again at the next start.
          incus config set ${name} user.ray.setup-hash=${setupHash}
        fi
      '';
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
        image = lib.mkOption {
          type = lib.types.str;
          default = "images:debian/13";
          description = "Image for the first start and for ray-box rebuild. The default setup needs a systemd distro.";
        };
        cpus = lib.mkOption {
          type = lib.types.ints.positive;
          default = 4;
        };
        memory = lib.mkOption {
          type = lib.types.str;
          default = "8GiB";
        };
        user = lib.mkOption {
          type = lib.types.str;
          default = "agent";
          description = "Login user in the box, uid 1000, with sudo. User installs run as this user.";
        };
        tailscale.enable = lib.mkEnableOption "Tailscale in the box, with its state on the home volume" // {
          default = true;
        };
        docker.enable = lib.mkEnableOption "Docker in the box" // {
          default = true;
        };
        t3 = {
          enable = lib.mkEnableOption "the T3 Code server in the box" // {
            default = true;
          };
          port = lib.mkOption {
            type = lib.types.port;
            default = 3773;
            description = "The T3 port, the one port the host may open in the box.";
          };
        };
        packageManager = lib.mkOption {
          type = lib.types.enum [
            "apt"
            "dnf"
            "pacman"
          ];
          default =
            if lib.hasInfix "fedora" config.image then
              "dnf"
            else if lib.hasInfix "archlinux" config.image then
              "pacman"
            else
              "apt";
          defaultText = lib.literalMD "`dnf` for a Fedora image, `pacman` for an Arch image, else `apt`";
          description = "Package manager in the box, for the default setup and for `packages`.";
        };
        packages = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [
            "gh"
            "eza"
          ];
          description = "Distro packages that the setup installs as root. The names are the distro's names.";
        };
        userInstalls = lib.mkOption {
          type = lib.types.attrsOf (lib.types.nullOr lib.types.lines);
          default = { };
          example = {
            uv = "curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh";
          };
          description = ''
            Bash scripts that run as the box user, after the rest of the setup, in name order.
            Each one runs again only when its text changes, so install into the home folder, such as ~/.local.
            Set one to null to drop it.
          '';
        };
        extraSetup = lib.mkOption {
          type = lib.types.lines;
          default = "";
          description = "Bash that runs as root after the setup and the packages.";
        };
        setup = lib.mkOption {
          # A string, not lines, so two values fail the build instead of joining.
          type = lib.types.str;
          default = builtins.readFile ./_box-setup.sh;
          defaultText = lib.literalExpression "builtins.readFile ./_box-setup.sh";
          description = ''
            Bash that the host runs as root in the box at the first start and after each change.
            A value replaces the default setup. Set it in one place only, else the build fails.
            It must be safe to run again.
            Keep what must survive a rebuild under /home.
            It can read the RAY_BOX_* variables and call ray_pkg_install.
          '';
        };
        setupFile = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "A file for `setup`, read when the system is built. Set this or `setup`, not both.";
        };
        script = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          internal = true;
          description = "The whole script that the host runs in the box.";
        };
      };
      config = {
        setup = lib.mkIf (config.setupFile != null) (builtins.readFile config.setupFile);
        script = setupText name config;
        userInstalls = {
          claude = lib.mkDefault "curl -fsSL https://claude.ai/install.sh | bash";
          codex = lib.mkDefault "npm install -g --prefix ~/.local @openai/codex";
        };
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
      ++ lib.mapAttrsToList (name: box: {
        assertion =
          builtins.match "[a-z][a-z0-9-]*" name != null
          && builtins.match "[a-z_][a-z0-9_-]*" box.user != null
          && lib.all (n: builtins.match "[A-Za-z0-9][A-Za-z0-9_-]*" n != null) (
            lib.attrNames box.userInstalls
          );
        message = "ray.isolation.boxes.${name}: a box name needs lowercase letters, digits and dashes, the user a lowercase login name, and a user install name letters, digits, dashes and underscores.";
      }) boxes;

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

      # The bridge that every box shares, set up once before the boxes.
      systemd.services = lib.mapAttrs' boxService boxes // {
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
          path = [ config.virtualisation.incus.package ];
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
    })
  ];
}
