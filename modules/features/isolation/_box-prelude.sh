# Helpers for every box setup, also a custom one.
# The host sets the RAY_BOX_* values above this file and runs the whole script as root.
# shellcheck shell=bash

# Installs packages with the box's package manager.
ray_pkg_install() {
  [ "$#" -gt 0 ] || return 0
  case $RAY_BOX_PACKAGE_MANAGER in
    apt)
      # A run cut off during an install leaves dpkg half done, with dependencies maybe missing.
      dpkg --configure -a || true
      apt-get update
      apt-get install -f -y
      DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
      ;;
    dnf) dnf install -y "$@" ;;
    # Arch does not support a partial upgrade, so the install upgrades the rest too.
    pacman) pacman -Syu --needed --noconfirm "$@" ;;
    *)
      echo "ray-box: unknown package manager $RAY_BOX_PACKAGE_MANAGER" >&2
      return 1
      ;;
  esac
}

# Runs one user install script as the box user.
# It skips the script while the marker in the user's home holds the same hash.
ray_user_install() {
  local name=$1 hash=$2 file=$3 home state
  home=$(getent passwd "$RAY_BOX_USER" | cut -d: -f6)
  state=$home/.local/state/ray-box
  if [ "$(cat "$state/$name" 2>/dev/null)" = "$hash" ]; then
    return 0
  fi
  chmod 0644 "$file"
  # A login shell, so the install sees the user's PATH and HOME.
  if ! runuser -l "$RAY_BOX_USER" -c "bash -euo pipefail $(printf %q "$file")"; then
    echo "ray-box: user install $name failed" >&2
    return 1
  fi
  if ! { runuser -u "$RAY_BOX_USER" -- mkdir -p "$state" &&
    printf '%s\n' "$hash" | runuser -u "$RAY_BOX_USER" -- tee "$state/$name" >/dev/null; }; then
    echo "ray-box: no marker for user install $name, it runs again next time" >&2
    return 1
  fi
}
