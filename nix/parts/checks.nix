{ inputs, ... }:
let
  testhostModule = ../../hosts/testhost;
  testhost = inputs.self.lib.mkHost { modules = [ testhostModule ]; };
in
{
  flake.nixosConfigurations.testhost = testhost;

  perSystem =
    { lib, pkgs, ... }:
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

      # VM tests need /dev/kvm, so they stay out of checks: nix build .#vmTests.smoke
      legacyPackages.vmTests.smoke = pkgs.testers.runNixOSTest {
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
          testhost.wait_for_unit("greetd.service")
          testhost.wait_for_unit("incus-preseed.service")
          testhost.succeed("incus network show incusbr0")
          testhost.succeed("command -v sway")
          testhost.wait_for_unit("home-manager-tester.service")
          testhost.succeed("test -x /etc/profiles/per-user/tester/bin/foot")
          testhost.succeed("systemctl list-dependencies --plain multi-user.target | grep -q ray-battery-limit")
          testhost.succeed("test $(systemctl show -P ConditionResult ray-battery-limit.service) = no")
          testhost.fail("command -v distrobox")
        '';
      };
    };
}
