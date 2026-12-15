{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.ray-install = pkgs.writeShellApplication {
        name = "ray-install";
        runtimeInputs = [
          inputs.disko.packages.${pkgs.stdenv.hostPlatform.system}.disko
          pkgs.nixos-install-tools
          pkgs.zfs
          pkgs.coreutils
        ];
        text = ''
          usage() {
            cat <<'EOF'
          usage: ray-install <flake>#<host>
                 ray-install finish <user> <uid>

          Wipes and formats the host's disks, installs the host into /mnt and leaves it mounted.
          The key files that ray.storage.disks names must exist first, and the install removes them.
          The ESP gets no fallback loader at /EFI/BOOT/BOOTX64.EFI, so firmware that boots a disk
          by its fallback loader does not pick this disk before the install has booted once.
          finish runs only the steps after the format, for an install that ran disko itself.
          EOF
          }

          # The format loads the keys from files. Later loads must ask, so the files can go.
          finish() {
            local user=$1 uid=$2 pool ds location
            local pools=()
            # Only the pools of the ray layout, never another pool that this machine imported.
            for pool in rpool dpool boxpool; do
              if zpool list "$pool" >/dev/null 2>&1; then pools+=("$pool"); fi
            done
            [ "''${#pools[@]}" -gt 0 ] || { echo "ray-install: no rpool, dpool or boxpool" >&2; return 1; }
            zfs list -H -o name,keylocation -t filesystem -r "''${pools[@]}" | while read -r ds location; do
              case $location in
                file://*) zfs set keylocation=prompt "$ds" ;;
              esac
            done
            # By number, because the installer has no such user.
            chown "$uid:100" "/mnt/home/$user"
            chmod 0700 "/mnt/home/$user"
          }

          case ''${1-} in
            "" | -h | --help) usage; exit 0 ;;
            finish) finish "$2" "$3"; exit 0 ;;
          esac

          ref=$1
          flake=''${ref%#*}
          host=''${ref#*#}
          attr="$flake#nixosConfigurations.$host.config"
          user=$(nix eval --raw "$attr.ray.user.name")
          uid=$(nix eval "$attr.users.users.$user.uid")
          keys=(
            "$(nix eval --raw "$attr.ray.storage.disks.privateKeyFile")"
            "$(nix eval --raw "$attr.ray.storage.disks.homeKeyFile")"
          )
          for key in "''${keys[@]}"; do
            [ -s "$key" ] || { echo "ray-install: missing key file $key" >&2; exit 1; }
          done

          # Also on a failure: no key file stays behind, and no half install takes over the boot.
          cleanup() {
            rm -f /mnt/boot/EFI/BOOT/BOOTX64.EFI "''${keys[@]}"
          }
          trap cleanup EXIT

          disko --mode destroy,format,mount --yes-wipe-all-disks --flake "$ref"
          finish "$user" "$uid"
          nixos-install --flake "$ref" --no-root-passwd --no-channel-copy
        '';
      };
    };
}
