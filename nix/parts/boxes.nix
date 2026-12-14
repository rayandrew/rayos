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
          host = {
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
              };
            };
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
              diskSize = 8192;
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
        '';
      };
    };
}
