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
      # One signed source per package manager, so each kind tests a source add, the package
      # list refresh that checks its signature and the removal. pacman names the section after
      # the repository, and the apk and xbps keys are the distros' own, which must stay.
      sources = {
        apt.tailscale = {
          uri = "https://pkgs.tailscale.com/stable/debian";
          suites = [ "trixie" ];
          components = [ "main" ];
          key = {
            url = "https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg";
            sha256 = "0fgvy4lc5rl48a36fxqjvq2f3cx1kj00p69giq5wd6164b7xl0ry";
          };
        };
        dnf.tailscale = {
          uri = "https://pkgs.tailscale.com/stable/fedora/$basearch";
          key = {
            url = "https://pkgs.tailscale.com/stable/fedora/repo.gpg";
            sha256 = "1kyp0nv9wai9dyjmdrd0m6mhh8cmp8i50v3yygckjj3pppgzgijk";
          };
        };
        pacman.archzfs = {
          uri = "https://archzfs.com/$repo/$arch";
          key = {
            url = "https://archzfs.com/archzfs.gpg";
            sha256 = "1d3qki2xr3f0sb7fi15pav9m5i4vj70qnamgm4amhj93xnb5chhj";
            fingerprint = "DDF7DB817396A49B2A2723F7403BD972F75D9D76";
          };
        };
        apk.testing = {
          uri = "https://dl-cdn.alpinelinux.org/alpine/edge/testing";
          tag = "testing";
          key = {
            url = "https://alpinelinux.org/keys/alpine-devel@lists.alpinelinux.org-6165ee59.rsa.pub";
            sha256 = "0gvkvyw37bxwq51l3bqp0bqg2lbi61bybbk6b6q7qpy0sfb4czi0";
            filename = "alpine-devel@lists.alpinelinux.org-6165ee59.rsa.pub";
          };
        };
        xbps.nonfree = {
          uri = "https://repo-default.voidlinux.org/current/nonfree";
          key = {
            url = "https://raw.githubusercontent.com/void-linux/xbps/master/data/60:ae:0c:d6:f0:95:17:80:bc:93:46:7a:89:af:a3:2d.plist";
            sha256 = "1rwygcczyadg5mr4x7l1bmvlqhvw6zk8ps34b247z4gfh44pv8gg";
            filename = "60:ae:0c:d6:f0:95:17:80:bc:93:46:7a:89:af:a3:2d.plist";
          };
        };
      };
      # The features run apart from the matrix, because they download much more.
      features = {
        tailscale.enable = false;
        os.debian.features = {
          devTools = true;
          docker = true;
          t3 = {
            enable = true;
            channel = "nightly";
          };
          codingAgents = [
            "claude"
            "codex"
          ];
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
          sources = sources.${k.pm};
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
            ray.isolation.boxes =
              lib.concatMapAttrs (kind: k: {
                "${kind}-a" = a kind k;
                "${kind}-b" = b kind k;
              }) kinds
              // {
                inherit features;
              };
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
          mkdir -p $out/features
          ln -s ${boxes.features.bundle} $out/features/a
          echo ${kinds.debian.image} > $out/features/image
          echo ${kinds.debian.user} > $out/features/user
          install -m 0755 ${./box-features.sh} $out/box-features.sh
        ''
      );
    };
}
