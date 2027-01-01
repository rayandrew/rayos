{ inputs, ... }:
{
  perSystem =
    {
      config,
      pkgs,
      ...
    }:
    let
      system = pkgs.stdenv.hostPlatform.system;
      # A NixOS container image built in the store, because the test VM has no internet.
      releases = import "${pkgs.path}/nixos/release.nix" {
        configuration = {
          environment.systemPackages = [ pkgs.socat ];
          # The Debian box has no firewall, so only the host walls stop traffic.
          networking.firewall.enable = false;
        };
      };
      imageMeta = "${releases.incusContainerMeta.${system}}/tarball/nixos-image-lxc-*-${system}.tar.xz";
      imageRoot = "${releases.incusContainerImage.${system}}/nixos-lxc-image-${system}.squashfs";
      testSetup = ''
        echo run >> /root/setup-runs
        id agent >/dev/null 2>&1 || useradd --uid 1000 --create-home agent
        [ -e /home/agent/keep ] || date +%s%N > /home/agent/keep
      '';
      # No internet in the test, so no default user installs.
      offline = {
        image = "testimg";
        cpus = 1;
        memory = "1GiB";
        setup = testSetup;
        userInstalls = {
          claude = null;
          codex = null;
        };
      };
      # A host that still uses the old single-box options.
      legacy = inputs.self.lib.mkHost {
        modules = [
          ../../hosts/testhost
          {
            nixpkgs.hostPlatform = "x86_64-linux";
            boot.loader.grub.enable = false;
            fileSystems."/" = {
              device = "/dev/disk/by-label/nixos";
              fsType = "ext4";
            };
            ray.isolation.agentBox = {
              enable = true;
              cpus = 3;
              t3Port = 3774;
              subnet = "10.178.0.1/24";
            };
          }
        ];
      };
      # The failed assertion messages of a host with these boxes, or the error when the type check throws.
      failures =
        boxes: extra:
        let
          host = inputs.self.lib.mkHost {
            modules = [
              ../../hosts/testhost
              {
                nixpkgs.hostPlatform = "x86_64-linux";
                boot.loader.grub.enable = false;
                fileSystems."/" = {
                  device = "/dev/disk/by-label/nixos";
                  fsType = "ext4";
                };
                ray.isolation.incus.enable = true;
                ray.isolation.boxes = boxes;
              }
              extra
            ];
          };
          r = builtins.tryEval (
            builtins.deepSeq (map (b: b.os) (builtins.attrValues host.config.ray.isolation.boxes)) (
              map (a: a.message) (builtins.filter (a: !a.assertion) host.config.assertions)
            )
          );
        in
        if r.success then r.value else [ "type error" ];
      refused =
        what: boxes: extra: hint:
        let
          f = failures boxes extra;
        in
        if builtins.any (m: m == "type error" || pkgs.lib.hasInfix hint m) f then
          ""
        else
          "echo 'not refused: ${what}'; exit 1\n";
      assertionScript =
        refused "two os kinds" {
          x.os = {
            debian = { };
            alpine = { };
          };
        } { } "type error"
        + refused "restart=always on devuan" {
          x.os.devuan.services.s = {
            command = [ "/bin/true" ];
            restart = "always";
          };
        } { } "sysvinit has no supervisor"
        + refused "shift on a volume" {
          x.shares.v = {
            volume = "v";
            path = "/v";
            shift = true;
          };
        } { ray.isolation.volumes.v = { }; } "`shift` works only on a host folder"
        + refused "a share of /etc" {
          x.shares.e = {
            source = "/etc";
            path = "/e";
          };
        } { } "is not a folder a box may mount"
        + refused "a share of //etc" {
          x.shares.e = {
            source = "//etc";
            path = "/e";
          };
        } { } "is not a folder a box may mount"
        + refused "a share over /home" {
          x.shares.h = {
            source = "/srv/h";
            path = "/home";
          };
        } { } "would hide a folder"
        + refused "a share over //home" {
          x.shares.h = {
            source = "/srv/h";
            path = "//home";
          };
        } { } "`path` is absolute and not /"
        + refused "one key name with two contents" {
          x.os.alpine.sources =
            let
              src = sha256: {
                uri = "https://example.org/alpine";
                key = {
                  url = "https://example.org/k.rsa.pub";
                  inherit sha256;
                  filename = "k.rsa.pub";
                };
              };
            in
            {
              a = src "0000000000000000000000000000000000000000000000000000";
              b = src "1111111111111111111111111111111111111111111111111111";
            };
        } { } "with different `sha256`"
        + refused "a tab in a package version" {
          x.os.debian.packages = [
            {
              name = "jq";
              version = "1\t2";
            }
          ];
        } { } "has a line break or a tab"
        + refused "a version on pacman" {
          x.os.arch.packages = [
            {
              name = "jq";
              version = "1";
            }
          ];
        } { } "needs apt, apk or dnf"
        + refused "docker on alpine" {
          x.os.alpine.features.docker = true;
        } { } "need a systemd kind"
        + refused "old options with os" {
          x = {
            os.debian = { };
            packages = [ "jq" ];
          };
        } { } "`os` replaces"
        + refused "the old T3 channel with os" {
          x = {
            os.debian = { };
            t3.channel = "nightly";
          };
        } { } "`os` replaces"
        + refused "a source with no key" {
          x.os.debian.sources.s = {
            uri = "https://example.org";
            suites = [ "stable" ];
          };
        } { } "needs a signing `key`";
      iso = legacy.config.ray.isolation;
      forwarded =
        iso.boxes.agent.cpus == 3
        && iso.boxes.agent.t3.port == 3774
        && iso.boxes.agent.memory == "8GiB"
        && iso.boxSubnet == "10.178.0.1/24"
        && legacy.config.systemd.services ? ray-agent-box
        && builtins.any (pkgs.lib.hasInfix "ray.isolation.agentBox is renamed") legacy.config.warnings;
    in
    {
      # The whole script that the host runs, with the default setup.
      checks.box-script = pkgs.runCommand "box-script-shellcheck" {
        nativeBuildInputs = [ pkgs.shellcheck ];
      } "shellcheck -s bash ${pkgs.writeText "agent-setup.sh" iso.boxes.agent.script} && touch $out";
      checks.boxes-legacy = pkgs.runCommand "boxes-legacy" { } (
        if forwarded then
          "touch $out"
        else
          "echo 'ray.isolation.agentBox does not forward to boxes.agent'; exit 1"
      );
      checks.boxes-driver = config.vmTests.boxes.driver;
      checks.box-assertions = pkgs.runCommand "box-assertions" { } (assertionScript + "touch $out");
      # Builds the bundle of every kind, and checks that each init got its own service file.
      checks.box-render = pkgs.runCommand "box-render" { } ''
        m=${config.packages.boxMatrix}
        expect() {
          grep -rqF -- "$2" "$m/$1/a/services/web/place" || { echo "$1: no '$2' in the web service"; exit 1; }
        }
        expect debian 'ExecStart=/var/lib/ray-box/bin/ray-box-exec /var/lib/ray-box/services/web'
        expect fedora 'User=agent'
        expect alpine 'supervisor=supervise-daemon'
        expect alpine 'checkpath -f -m 0640 -o agent /var/log/ray/web.log'
        expect void 'exec chpst -u agent /var/lib/ray-box/bin/ray-box-exec'
        expect devuan 'start-stop-daemon --start'
        grep -qx 'RAY_MATRIX=1' "$m/debian/a/services/web/own/env"
        grep -qx '/bin/sleep' "$m/debian/a/services/web/own/argv"
        touch $out
      '';
      # The features step of a systemd kind is the old setup script with new switches.
      checks.box-features =
        let
          host = inputs.self.lib.mkHost {
            modules = [
              ../../hosts/testhost
              {
                nixpkgs.hostPlatform = "x86_64-linux";
                boot.loader.grub.enable = false;
                fileSystems."/" = {
                  device = "/dev/disk/by-label/nixos";
                  fsType = "ext4";
                };
                ray.isolation.incus.enable = true;
                ray.isolation.boxes.deb.os.debian.features = {
                  devTools = true;
                  docker = true;
                  t3.enable = true;
                  codingAgents = [
                    "claude"
                    "codex"
                  ];
                };
              }
            ];
          };
          b = host.config.ray.isolation.boxes.deb.bundle;
        in
        pkgs.runCommand "box-features" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
          shellcheck -s bash ${b}/features.sh
          grep -q 'export RAY_BOX_CONVERGE=1' ${b}/features.sh
          grep -q 'claude' ${b}/tools.tsv
          grep -q 'codex' ${b}/tools.tsv
          touch $out
        '';
      checks.box-guest-shellcheck =
        let
          g = ../../modules/features/isolation/_guest;
        in
        pkgs.runCommand "box-guest-shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
          cd ${g}
          shellcheck -s sh converge.sh env-exec.sh users.sh keys.sh pm/*.sh init/*.sh
          shellcheck -s sh ${./box-keys-test.sh}
          sh ${./box-keys-test.sh} ${g}/keys.sh
          shellcheck -s bash ${./box-matrix.sh} ${./box-features.sh}
          touch $out
        '';
      # The VM test has no internet, so it cannot run the default setup.
      checks.box-setup =
        pkgs.runCommand "box-setup-shellcheck"
          {
            nativeBuildInputs = [ pkgs.shellcheck ];
          }
          "shellcheck ${../../modules/features/isolation/_box-prelude.sh} ${../../modules/features/isolation/_box-setup.sh} && touch $out";

      vmTests.boxes = pkgs.testers.runNixOSTest {
        name = "ray-boxes";
        nodes = {
          host =
            { lib, ... }:
            {
              imports = [ inputs.self.nixosModules.default ];
              ray = {
                user.name = "tester";
                isolation.incus.enable = true;
                isolation.boxes = {
                  agent = offline // {
                    userInstalls = offline.userInstalls // {
                      hello = "echo run >> ~/installs";
                    };
                  };
                  other = offline // {
                    t3.enable = false;
                  };
                  nix = {
                    cpus = 1;
                    memory = "1GiB";
                    tailscale.enable = false;
                    os.nixos = {
                      config = {
                        environment.etc."ray-marker".text = lib.mkDefault "a";
                        documentation.enable = false;
                        # A service reads the secret the way the bot services do.
                        systemd.services.read-token = {
                          wantedBy = [ "multi-user.target" ];
                          serviceConfig = {
                            Type = "oneshot";
                            RemainAfterExit = true;
                            LoadCredential = "token:/run/ray-secrets/token";
                            DynamicUser = true;
                            RuntimeDirectory = "read-token";
                          };
                          script = ''cat "$CREDENTIALS_DIRECTORY/token" > /run/read-token/token'';
                        };
                      };
                      secrets.token = "/run/test-secret";
                    };
                    shares.data = {
                      source = "/srv/share";
                      path = "/share";
                    };
                  };
                };
              };
              # A second config of the nix box, for the push, the switch and the rollback.
              specialisation.changed.configuration = {
                ray.isolation.boxes.nix.os.nixos.config.environment.etc."ray-marker".text = "b";
              };
              systemd.tmpfiles.rules = [
                "d /srv/share 0755 root root -"
                "f /srv/share/hello 0644 root root - hi"
                "f /run/test-secret 0400 root root - s3cret"
              ];
              services.openssh.enable = true;
              # The test framework gives eth1 a LAN address. This one routes to the internet stand-in.
              networking.interfaces.eth1.ipv4.addresses = [
                {
                  address = "198.51.100.2";
                  prefixLength = 24;
                }
              ];
              virtualisation = {
                vlans = [ 1 ];
                memorySize = 4096;
                cores = 2;
                diskSize = 16384;
              };
              system.stateVersion = "26.11";
            };
          # One machine for two stand-ins: a LAN neighbour and a server on the internet.
          outside = {
            networking.interfaces.eth1.ipv4.addresses = [
              {
                address = "198.51.100.1";
                prefixLength = 24;
              }
            ];
            virtualisation.vlans = [ 1 ];
            networking.firewall.allowedTCPPorts = [ 80 ];
            systemd.services.web = {
              wantedBy = [ "multi-user.target" ];
              script = "exec ${pkgs.socat}/bin/socat TCP-LISTEN:80,fork,reuseaddr SYSTEM:'echo hi'";
            };
          };
        };
        testScript = ''
          def box(cmd, name="agent"):
              return f"incus exec {name} -- bash -c '{cmd}'"

          def reach(addr, port, name="agent"):
              return box(f"timeout 5 bash -c \"echo > /dev/tcp/{addr}/{port}\"", name)

          def lan_ip(machine):
              return machine.succeed("ip -4 -o addr show eth1 | grep -o '192\\.168\\.1\\.[0-9]*'").split()[0]

          def link_local(cmd):
              out = host.succeed(cmd).split()
              return out[out.index("inet6") + 1].split("/")[0] if "inet6" in out else ""

          start_all()
          outside.wait_for_unit("web.service")
          host.wait_for_unit("incus-preseed.service")
          host.succeed("systemctl stop ray-agent-box.service ray-other-box.service")
          host.succeed("incus image import ${imageMeta} ${imageRoot} --alias testimg")
          host.succeed("systemctl restart --wait ray-agent-box.service")
          host.succeed("systemctl restart --wait ray-other-box.service")
          host.succeed("test $(incus exec agent -- cat /root/setup-runs | wc -l) -eq 1")
          keep = host.succeed("incus exec agent -- cat /home/agent/keep")

          with subtest("each box has its own home, and a user install runs as the user"):
              assert host.succeed("incus exec other -- cat /home/agent/keep") != keep
              host.succeed("test $(incus exec agent -- stat -c %U /home/agent/installs) = agent")
              host.succeed("test $(incus exec agent -- cat /home/agent/installs | wc -l) -eq 1")
              host.fail("incus exec other -- test -e /home/agent/installs")

          with subtest("an unchanged setup does not run again, a cleared hash does"):
              host.succeed("systemctl restart --wait ray-agent-box.service")
              host.succeed("test $(incus exec agent -- cat /root/setup-runs | wc -l) -eq 1")
              host.succeed("incus config unset agent user.ray.setup-hash")
              host.succeed("systemctl restart --wait ray-agent-box.service")
              host.succeed("test $(incus exec agent -- cat /root/setup-runs | wc -l) -eq 2")
              # The user install is unchanged, so its marker skips it.
              host.succeed("test $(incus exec agent -- cat /home/agent/installs | wc -l) -eq 1")

          with subtest("rebuild replaces the root and keeps /home"):
              # With two boxes the name is needed.
              host.fail("ray-box rebuild")
              host.succeed("ray-box rebuild agent")
              host.wait_until_succeeds("test $(incus exec agent -- cat /root/setup-runs | wc -l) -eq 1")
              host.wait_until_succeeds("systemctl show -P ActiveState ray-agent-box.service | grep -qx inactive")
              assert host.succeed("incus exec agent -- cat /home/agent/keep") == keep
              host.succeed("test $(incus exec agent -- cat /home/agent/installs | wc -l) -eq 1")

          with subtest("walls"):
              host.wait_for_open_port(22)
              host.wait_until_succeeds(box("ip -4 addr show eth0 | grep -q 10.177.0."), timeout=60)
              host.succeed(reach("198.51.100.1", 80))
              host.succeed(reach("10.177.0.1", 53))
              host.fail(reach("10.177.0.1", 22))
              host.fail(reach(lan_ip(host), 22))
              host.fail(reach("198.51.100.2", 22))
              host.fail(reach(lan_ip(outside), 80))

          with subtest("only the T3 port is open from the host"):
              host.succeed(box("systemd-run socat TCP-LISTEN:3773,fork,reuseaddr SYSTEM:true"))
              host.succeed(box("systemd-run socat TCP-LISTEN:2222,fork,reuseaddr SYSTEM:true"))
              host.wait_until_succeeds(box("ss -ltn | grep -q :2222"))
              ip = host.succeed("incus list agent -c4 -f csv | cut -d' ' -f1").strip()
              host.wait_until_succeeds(f"timeout 5 bash -c 'echo > /dev/tcp/{ip}/3773'", timeout=30)
              host.fail(f"timeout 5 bash -c 'echo > /dev/tcp/{ip}/2222'")

          with subtest("a box with T3 off has no port open from the host"):
              host.wait_until_succeeds(box("ip -4 addr show eth0 | grep -q 10.177.0.", "other"), timeout=60)
              host.succeed(box("systemd-run socat TCP-LISTEN:3773,fork,reuseaddr SYSTEM:true", "other"))
              host.wait_until_succeeds(box("ss -ltn | grep -q :3773", "other"))
              other = host.succeed("incus list other -c4 -f csv | cut -d' ' -f1").strip()
              host.fail(f"timeout 5 bash -c 'echo > /dev/tcp/{other}/3773'")

          with subtest("boxes cannot reach each other"):
              host.wait_until_succeeds(box("ip -4 addr show eth0 | grep -q 10.177.0.", "other"), timeout=60)
              host.succeed(reach("198.51.100.1", 80, "other"))
              host.succeed(box("systemd-run socat TCP6-LISTEN:2222,fork,reuseaddr SYSTEM:true", "other"))
              host.wait_until_succeeds(box("ss -ltn | grep -q :2222", "other"))
              # The listener takes IPv4 too, so the fail below is the wall, not a missing listener.
              host.succeed(reach(other, 2222, "other"))
              host.fail(reach(other, 2222))
              host.fail(box("timeout 10 getent hosts other"))
              ll = link_local(box("ip -6 -o addr show eth0 scope link", "other"))
              host.succeed(box(f"timeout 5 socat -u /dev/null TCP6:[{ll}%eth0]:2222", "other"))
              host.fail(box(f"timeout 5 socat -u /dev/null TCP6:[{ll}%eth0]:2222"))
              # No IPv6 address on the bridge means no IPv6 path from a box to the host.
              host.fail("ip -6 addr show raybox0 | grep -q inet6")

          def nix_box(cmd):
              return host.succeed(f"incus exec nix -- /run/current-system/sw/bin/sh -c '{cmd}'").strip()

          with subtest("an os.nixos box runs its own system, with a secret and a read-only share"):
              host.succeed("systemctl restart --wait ray-nix-box.service")
              assert nix_box("cat /etc/ray-marker") == "a"
              assert nix_box("cat /run/ray-secrets/token") == "s3cret"
              assert nix_box("stat -c %U /run/ray-secrets/token") == "root"
              host.wait_until_succeeds("incus exec nix -- /run/current-system/sw/bin/test -s /run/read-token/token", timeout=60)
              assert nix_box("cat /run/read-token/token") == "s3cret"
              assert "Credential=" not in nix_box("cat /run/systemd/system/service.d/zzz-lxc-service.conf")
              assert nix_box("cat /share/hello") == "hi"
              host.fail("incus exec nix -- /run/current-system/sw/bin/touch /share/x")
              host.fail("incus exec nix -- /run/current-system/sw/bin/touch /run/ray-secrets/x")
              # No Docker in the box, so no nesting.
              host.fail("incus config show nix --expanded | grep -q 'security.nesting'")
              nix_box("touch /var/lib/keep")

          with subtest("rebuild of an os.nixos box gives a fresh root and keeps /var/lib"):
              nix_box("touch /root/gone")
              host.succeed("ray-box rebuild nix")
              host.wait_until_succeeds("systemctl show -P ActiveState ray-nix-box.service | grep -qx inactive", timeout=600)
              nix_box("test -e /var/lib/keep")
              nix_box("test ! -e /root/gone")
              assert nix_box("cat /run/ray-secrets/token") == "s3cret"

          with subtest("a changed os.nixos config is pushed and switched, and rollback goes back"):
              host.succeed("/run/current-system/specialisation/changed/bin/switch-to-configuration test")
              host.wait_until_succeeds("test $(incus exec nix -- /run/current-system/sw/bin/cat /etc/ray-marker) = b", timeout=600)
              # The switch holds a lock in the box until the host service ends.
              host.wait_until_succeeds("systemctl show -P ActiveState ray-nix-box.service | grep -qx inactive", timeout=600)
              host.succeed("ray-box rollback nix")
              assert nix_box("cat /etc/ray-marker") == "a"
        '';
      };
    };
}
