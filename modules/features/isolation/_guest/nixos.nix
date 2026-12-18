# Evaluates the NixOS system of an os.nixos box on the host.
# The host builds it, imports it as the box's first image and later pushes each new closure.
{
  pkgs,
  lib,
  servicesModule,
}:
name: tailscale: cfg:
import "${pkgs.path}/nixos/lib/eval-config.nix" {
  system = null;
  inherit (cfg) specialArgs;
  modules = [
    "${pkgs.path}/nixos/modules/virtualisation/lxc-container.nix"
    servicesModule
    {
      nixpkgs.hostPlatform = lib.mkDefault pkgs.stdenv.hostPlatform.system;
      # With no nesting, the LXC generator clears LoadCredential= and ImportCredential= for every
      # service. systemd falls back to a plain credentials folder in the box, so keep them.
      nixpkgs.overlays = [
        # Only the generator changes, so distrobuilder itself is not built again.
        (
          _: prev:
          let
            generator = prev.distrobuilder.generator.overrideAttrs (gen: {
              # The ImportCredential= pattern also takes the line for privileged boxes.
              postPatch = (gen.postPatch or "") + ''
                sed -i -e '/echo "LoadCredential="/d' -e '/echo "ImportCredential="/d' distrobuilder/lxc.generator
                if grep -n 'Credential=' distrobuilder/lxc.generator; then
                  echo "lxc.generator still sets a credential, update the sed in _guest/nixos.nix" >&2
                  exit 1
                fi
              '';
            });
          in
          {
            distrobuilder = prev.distrobuilder // {
              inherit generator;
              passthru = prev.distrobuilder.passthru // {
                inherit generator;
              };
            };
          }
        )
      ];
      networking.hostName = lib.mkDefault name;
      system.stateVersion = lib.mkDefault lib.trivial.release;
      # The box has no nesting unless it runs containers, so the Nix build sandbox cannot start.
      nix.settings.sandbox = lib.mkDefault false;
      # The same network setup as the NixOS Incus image.
      networking = {
        dhcpcd.enable = false;
        useDHCP = false;
        useHostResolvConf = false;
      };
      systemd.network = {
        enable = true;
        networks."50-eth0" = {
          matchConfig.Name = "eth0";
          networkConfig.DHCP = "ipv4";
          linkConfig.RequiredForOnline = "routable";
        };
      };
    }
    # Its state stays on the /var/lib volume, so a rebuild keeps the same node.
    { services.tailscale.enable = lib.mkDefault tailscale; }
    # systemd mounts a fresh /run at boot, so Incus mounts the secrets outside /run and the
    # guest binds them in before the services start.
    (lib.mkIf (cfg.secrets != { }) {
      fileSystems."/run/ray-secrets" = {
        device = "/.ray-secrets";
        fsType = "none";
        options = [
          "bind"
          "ro"
        ];
      };
    })
  ]
  ++ cfg.modules
  ++ [ cfg.config ];
}
