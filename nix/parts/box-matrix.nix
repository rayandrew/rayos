# Bundles for the box matrix: two configs per OS kind, `a` that adds things and `b` that removes
# them. box-matrix.sh runs them in real Incus boxes, which needs the internet, so not in a VM test.
{ inputs, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    let
      kinds = import ../../modules/features/isolation/_guest/kinds.nix;
      canHold =
        pm:
        lib.elem pm [
          "apt"
          "dnf"
          "pacman"
          "xbps"
        ];
      jq =
        k:
        if canHold k.pm then
          {
            name = "jq";
            hold = true;
          }
        else
          "jq";
      # A source with a key, so the apt kinds test a source add and its removal.
      tailscale = {
        uri = "https://pkgs.tailscale.com/stable/debian";
        suites = [ "trixie" ];
        components = [ "main" ];
        key = {
          url = "https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg";
          sha256 = "0fgvy4lc5rl48a36fxqjvq2f3cx1kj00p69giq5wd6164b7xl0ry";
        };
      };
      a = kind: k: {
        # The kinds with no systemd get Tailscale as a package and a service of converge.
        tailscale.enable = k.init != "systemd";
        os.${kind} = {
          packages = [
            (jq k)
            "tree"
          ];
          groups.rmgroup = { };
          users.rmuser.extraGroups = [ "rmgroup" ];
          files."/etc/ray-matrix".text = "a\n";
          # The test writes this file first, so converge must refuse it.
          files."/etc/ray-clash".text = "rayos\n";
          services.web = {
            command = [
              "/bin/sleep"
              "1000000"
            ];
            inherit (k) user;
            environment.RAY_MATRIX = "1";
            restart = if k.init == "sysvinit" then "no" else "always";
          };
          tools.hello.install = "echo hi > ~/hello";
          sources = lib.optionalAttrs (k.pm == "apt") { inherit tailscale; };
        };
      };
      b = kind: _k: {
        tailscale.enable = false;
        os.${kind} = {
          prune = true;
          packages = [ "jq" ];
        };
      };
      host = inputs.self.lib.mkHost {
        modules = [
          ../../hosts/testhost
          {
            nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
            boot.loader.grub.enable = false;
            fileSystems."/" = {
              device = "/dev/disk/by-label/nixos";
              fsType = "ext4";
            };
            ray.isolation.incus.enable = true;
            ray.isolation.boxes = lib.concatMapAttrs (kind: k: {
              "${kind}-a" = a kind k;
              "${kind}-b" = b kind k;
            }) kinds;
          }
        ];
      };
      boxes = host.config.ray.isolation.boxes;
    in
    {
      packages.boxMatrix = pkgs.runCommand "box-matrix" { } (
        lib.concatStrings (
          lib.mapAttrsToList (kind: k: ''
            mkdir -p $out/${kind}
            ln -s ${boxes."${kind}-a".bundle} $out/${kind}/a
            ln -s ${boxes."${kind}-b".bundle} $out/${kind}/b
            echo ${k.image} > $out/${kind}/image
            echo ${k.init} > $out/${kind}/init
            echo ${k.pm} > $out/${kind}/pm
            echo ${k.user} > $out/${kind}/user
          '') kinds
        )
        + ''
          install -m 0755 ${./box-matrix.sh} $out/box-matrix.sh
        ''
      );
    };
}
