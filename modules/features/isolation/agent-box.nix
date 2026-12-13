{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.ray.isolation.agentBox;
  inherit (cfg) name;
  bridge = "raybox0";
  acl = "ray-box";
  profile = "ray-${name}";
  volume = "${name}-home";
  gateway = lib.head (lib.splitString "/" cfg.subnet);
  setupHash = builtins.hashString "sha256" cfg.setup;
  setupFile = pkgs.writeText "ray-${name}-setup.sh" cfg.setup;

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

  networkYaml = pkgs.writeText "ray-network.json" (
    builtins.toJSON {
      config = {
        "ipv4.address" = cfg.subnet;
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

  aclYaml = pkgs.writeText "ray-acl.json" (
    builtins.toJSON {
      description = "ray boxes: internet only, every new connection logged";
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
        {
          action = "allow";
          source = "${gateway}/32";
          protocol = "tcp";
          destination_port = toString cfg.t3Port;
          state = "logged";
        }
      ];
    }
  );

  profileYaml = pkgs.writeText "ray-profile.json" (
    builtins.toJSON {
      description = "the ${name} box";
      config = {
        "limits.cpu" = toString cfg.cpus;
        "limits.memory" = cfg.memory;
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
          source = volume;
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
          "security.acls" = acl;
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

  ray-box = pkgs.writeShellApplication {
    name = "ray-box";
    runtimeInputs = [
      config.virtualisation.incus.package
      pkgs.systemd
    ];
    text = ''
      usage() {
        echo "usage: ray-box rebuild    replace the ${name} box's root disk with a fresh ${cfg.image}, keep /home" >&2
      }
      case ''${1-} in
        rebuild)
          if [ "$(id -u)" != 0 ]; then
            echo "ray-box: run as root" >&2
            exit 1
          fi
          systemctl stop ray-${name}-box.service
          incus stop --force ${name} 2>/dev/null || true
          incus rebuild ${cfg.image} ${name} --force
          incus config set ${name} user.ray.setup-hash=
          systemctl restart ray-${name}-box.service
          echo "ray-box: setup runs now, follow it with: journalctl -fu ray-${name}-box"
          ;;
        *) usage; exit 2 ;;
      esac
    '';
  };
in
{
  options.ray.isolation.agentBox = {
    enable = lib.mkEnableOption "the agent box, one Incus system container for the agents";
    name = lib.mkOption {
      type = lib.types.str;
      default = "agent";
      description = "Instance name. The home volume is <name>-home.";
    };
    image = lib.mkOption {
      type = lib.types.str;
      default = "images:debian/13";
      description = "Image for the first start and for ray-box rebuild.";
    };
    subnet = lib.mkOption {
      type = lib.types.str;
      default = "10.177.0.1/24";
      description = "Gateway address and prefix of the box bridge.";
    };
    cpus = lib.mkOption {
      type = lib.types.ints.positive;
      default = 4;
    };
    memory = lib.mkOption {
      type = lib.types.str;
      default = "8GiB";
    };
    t3Port = lib.mkOption {
      type = lib.types.port;
      default = 3773;
      description = "The one port the host may open in the box.";
    };
    setup = lib.mkOption {
      type = lib.types.lines;
      default = builtins.replaceStrings [ "port=3773" ] [ "port=${toString cfg.t3Port}" ] (
        builtins.readFile ./_agent-box-setup.sh
      );
      defaultText = lib.literalExpression "builtins.readFile ./_agent-box-setup.sh";
      description = ''
        Bash script that the host runs as root in the box at the first start and after each change.
        It must be idempotent. Keep what must survive a rebuild under /home.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.ray.isolation.incus.enable;
        message = "ray.isolation.agentBox needs ray.isolation.incus.";
      }
    ];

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

    systemd.services."ray-${name}-box" = {
      description = "Create, start and set up the ${name} box";
      # With locked private data, the box starts only after the unlock.
      wantedBy = [
        (if config.ray.storage.unlock.enable then "ray-unlocked.target" else "multi-user.target")
      ];
      after = [
        "incus.service"
        "incus-preseed.service"
      ];
      wants = [ "incus-preseed.service" ];
      requires = [ "incus.service" ];
      unitConfig.ConditionPathIsMountPoint = lib.mkIf config.ray.storage.unlock.enable "/var/lib/incus";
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
        incus network show ${bridge} >/dev/null 2>&1 \
          || incus network create ${bridge} ipv4.address=${cfg.subnet} ipv4.nat=true ipv6.address=none
        incus network edit ${bridge} < ${networkYaml}
        incus network acl show ${acl} >/dev/null 2>&1 || incus network acl create ${acl}
        incus network acl edit ${acl} < ${aclYaml}
        incus storage volume show default ${volume} >/dev/null 2>&1 \
          || incus storage volume create default ${volume}
        incus profile show ${profile} >/dev/null 2>&1 || incus profile create ${profile}
        incus profile edit ${profile} < ${profileYaml}

        # The first image download waits for the network here, not in boot or ray-unlock.
        for _ in $(seq 30); do
          incus info ${name} >/dev/null 2>&1 && break
          incus init ${cfg.image} ${name} --profile ${profile} || sleep 10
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
  };
}
