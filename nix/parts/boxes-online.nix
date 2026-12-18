# The host side of os.<kind> boxes on a real NixOS host: the ray-<name>-box service downloads
# the distro image, pushes the bundle and converges, the drift timer repairs and ray-box rebuild
# starts over. The distros need the internet, which the Nix build sandbox blocks, so this test
# runs only through its driver: just boxes-online
{ inputs, ... }:
{
  perSystem =
    { config, pkgs, ... }:
    let
      os = kind: {
        cpus = 1;
        memory = "1GiB";
        tailscale.enable = false;
        os.${kind} = {
          packages = [ "jq" ];
          files."/etc/ray-online".text = "${kind}\n";
          services.web.command = [
            "/bin/sleep"
            "1000000"
          ];
        };
      };
    in
    {
      checks.boxes-online-driver = config.vmTests.boxes-online.driver;

      vmTests.boxes-online = pkgs.testers.runNixOSTest {
        name = "ray-boxes-online";
        nodes.host = {
          imports = [ inputs.self.nixosModules.default ];
          ray = {
            user.name = "tester";
            isolation.incus.enable = true;
            # One systemd kind and one without systemd, since the host waits for each boot its own way.
            isolation.boxes = {
              deb = os "debian";
              alp = os "alpine";
            };
          };
          # eth0 is QEMU's user network, which reaches the internet when the driver runs outside the sandbox.
          networking.interfaces.eth0.useDHCP = true;
          virtualisation = {
            memorySize = 4096;
            cores = 2;
            diskSize = 16384;
          };
          system.stateVersion = "26.11";
        };
        testScript = ''
          def converged(name):
              host.wait_until_succeeds(f"test -n \"$(incus config get {name} user.ray.setup-hash)\"", timeout=1200)

          def check(name, kind):
              host.succeed(f"test \"$(incus exec {name} -- cat /etc/ray-online)\" = {kind}")
              host.succeed(f"incus exec {name} -- sh -c 'command -v jq'")
              host.wait_until_succeeds(f"incus exec {name} -- sh -c 'grep -qs ^/bin/sleep /proc/[0-9]*/cmdline'", timeout=60)

          start_all()
          host.wait_for_unit("incus-preseed.service")
          # Fails fast with a clear line when the driver runs in the sandbox, which has no internet.
          host.wait_until_succeeds("getent hosts images.linuxcontainers.org", timeout=60)

          with subtest("the box service converges each kind"):
              converged("deb")
              converged("alp")
              check("deb", "debian")
              check("alp", "alpine")

          with subtest("the drift unit puts back a removed file"):
              host.succeed("incus exec deb -- rm /etc/ray-online")
              host.succeed("systemctl start --wait ray-deb-box-drift.service")
              check("deb", "debian")

          with subtest("rebuild gives a fresh root and converges again"):
              host.succeed("incus exec alp -- touch /root/old-root")
              host.succeed("ray-box rebuild alp")
              converged("alp")
              host.fail("incus exec alp -- test -e /root/old-root")
              check("alp", "alpine")
        '';
      };
    };
}
