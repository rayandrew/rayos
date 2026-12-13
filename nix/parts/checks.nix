{ inputs, ... }:
let
  testhostModule = ../../hosts/testhost;
  testhost = inputs.self.lib.mkHost {
    modules = [
      testhostModule
      {
        nixpkgs.hostPlatform = "x86_64-linux";
        boot.loader.grub.enable = false;
        fileSystems."/" = {
          device = "/dev/disk/by-label/nixos";
          fsType = "ext4";
        };
      }
    ];
  };
in
{
  flake.nixosConfigurations.testhost = testhost;

  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      checks.testhost = testhost.config.system.build.toplevel;

      checks.profiles =
        let
          expect = {
            "ray.hardware.battery.enable" = true;
            "ray.hardware.zfs.enable" = true;
            "ray.desktop.sway.enable" = true;
            "ray.isolation.incus.enable" = true;
            "ray.compat.distrobox.enable" = false;
            "ray.compat.appimage.enable" = true;
            "virtualisation.podman.enable" = false;
            "ray.hardware.firmware.enable" = true;
            "ray.network.ssh.enable" = true;
            "ray.network.networkManager.enable" = true;
            "services.openssh.settings.PasswordAuthentication" = false;
          };
          actual = path: lib.getAttrFromPath (lib.splitString "." path) testhost.config;
          wrong = lib.filterAttrs (path: want: actual path != want) expect;
        in
        pkgs.runCommand "ray-profiles" { } (
          if wrong == { } then
            "touch $out"
          else
            ''
              echo "options with the wrong value: ${lib.concatStringsSep ", " (lib.attrNames wrong)}"
              exit 1
            ''
        );

      # The run needs /dev/kvm, so checks build only the driver: nix build .#vmTests.smoke
      checks.smoke-driver = config.vmTests.smoke.driver;

      vmTests.smoke = pkgs.testers.runNixOSTest {
        name = "ray-smoke";
        nodes.testhost = {
          imports = [
            inputs.self.nixosModules.default
            testhostModule
          ];
          virtualisation.memorySize = 3072;
          virtualisation.cores = 2;
        };
        testScript = ''
          testhost.wait_for_unit("multi-user.target")
          testhost.wait_for_unit("tailscaled.service")
          testhost.wait_for_unit("sshd.service")
          testhost.wait_for_unit("NetworkManager.service")
          testhost.wait_for_unit("greetd.service")
          testhost.wait_for_unit("incus-preseed.service")
          testhost.succeed("incus network show incusbr0")
          testhost.succeed("incus create --empty smoke-box")
          testhost.succeed("incus config show smoke-box --expanded | grep -q 'pool: default'")
          testhost.succeed("command -v sway")
          testhost.wait_for_unit("home-manager-tester.service")
          testhost.succeed("test -x /etc/profiles/per-user/tester/bin/foot")
          testhost.wait_until_succeeds("journalctl -u ray-battery-limit | grep -q 'no charge limit files'", timeout=120)
          # Fake battery files that show up after the service starts, as a slow driver does.
          testhost.succeed("mount -t tmpfs none /sys/class/power_supply")
          testhost.succeed("systemctl restart ray-battery-limit")
          run = testhost.succeed("systemctl show -P InvocationID ray-battery-limit").strip()
          testhost.wait_until_succeeds(f"journalctl _SYSTEMD_INVOCATION_ID={run} | grep -q 'waiting for BAT0'", timeout=30)
          testhost.succeed("mkdir /sys/class/power_supply/BAT0")
          testhost.succeed("echo 90 > /sys/class/power_supply/BAT0/charge_control_start_threshold")
          # A rename makes the end file appear with its value already in it.
          testhost.succeed("cd /sys/class/power_supply/BAT0 && echo 95 > .end && mv .end charge_control_end_threshold")
          testhost.wait_until_succeeds("grep -qx 80 /sys/class/power_supply/BAT0/charge_control_end_threshold", timeout=30)
          testhost.wait_until_succeeds("grep -qx 40 /sys/class/power_supply/BAT0/charge_control_start_threshold", timeout=30)
          testhost.fail("command -v distrobox")
        '';
      };
    };
}
