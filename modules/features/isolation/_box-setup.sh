# Default setup of a ray box on a systemd distro: Debian, Ubuntu, Fedora or Arch.
# The host runs it as root at the first start and after each change, so every step must be safe to run again.
# Only /home survives ray-box rebuild, so state that must last lives there.
# A box with `os` runs it as its features step, after converge made the user.
# shellcheck shell=bash
user=$RAY_BOX_USER

for _ in $(seq 60); do
  getent hosts github.com >/dev/null && break
  sleep 2
done

case $RAY_BOX_PACKAGE_MANAGER in
  apt)
    base=(ca-certificates curl sudo)
    dev=(gnupg git openssh-client jq ripgrep unzip
      build-essential python3 python3-venv nodejs npm chromium xvfb x11vnc)
    docker=(docker.io docker-cli)
    ;;
  dnf)
    base=(ca-certificates curl sudo)
    dev=(gnupg2 git openssh-clients jq ripgrep unzip
      gcc gcc-c++ make python3 nodejs npm chromium xorg-x11-server-Xvfb x11vnc)
    docker=(moby-engine iptables-nft)
    ;;
  pacman)
    base=(ca-certificates curl sudo)
    dev=(gnupg git openssh jq ripgrep unzip
      base-devel python nodejs npm chromium xorg-server-xvfb x11vnc)
    docker=(docker)
    ;;
  *)
    echo "ray-box: the default setup has no package list for $RAY_BOX_PACKAGE_MANAGER" >&2
    exit 1
    ;;
esac
if [ "$RAY_BOX_DEV_TOOLS" = 1 ]; then
  base+=("${dev[@]}")
fi
# Ubuntu's chromium is a snap stub, and snaps do not run in the box.
if grep -qx 'ID=ubuntu' /etc/os-release; then
  keep=()
  for p in "${base[@]}"; do
    [ "$p" = chromium ] || keep+=("$p")
  done
  base=("${keep[@]}")
fi
if [ "$RAY_BOX_DOCKER" = 1 ]; then
  base+=("${docker[@]}")
fi
ray_pkg_install "${base[@]}"

if [ "$RAY_BOX_TAILSCALE" = 1 ]; then
  # The official installer adds the Tailscale repository for this distro.
  if ! command -v tailscale >/dev/null; then
    curl -fsSL https://tailscale.com/install.sh | sh
  fi
  # The tailnet identity lives on the home volume, so a rebuild keeps the same node.
  # systemd refuses a symlink as a state directory, so bind the home folder over it.
  install -d -m 0700 /home/.ray/tailscale
  if [ -L /var/lib/tailscale ]; then
    rm /var/lib/tailscale
  fi
  install -d -m 0700 /var/lib/tailscale
  install -d /etc/systemd/system/tailscaled.service.d
  cat >/etc/systemd/system/tailscaled.service.d/ray-state.conf <<'EOF'
[Service]
BindPaths=/home/.ray/tailscale:/var/lib/tailscale
EOF
  systemctl daemon-reload
  systemctl reset-failed tailscaled || true
  systemctl enable tailscaled
  systemctl restart tailscaled
fi

# A box with `os` gets its user and this file from converge.
if [ "$RAY_BOX_CONVERGE" != 1 ]; then
  if ! id "$user" >/dev/null 2>&1; then
    useradd --uid 1000 --create-home --shell /bin/bash "$user"
  fi
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$user" >"/etc/sudoers.d/$user"
  chmod 0440 "/etc/sudoers.d/$user"
  if ! grep -Eq '^[@#]includedir /etc/sudoers.d' /etc/sudoers; then
    echo '@includedir /etc/sudoers.d' >>/etc/sudoers
  fi
  # Login shells find what user installs put in ~/.local/bin.
  cat >/etc/profile.d/ray-box.sh <<'EOF'
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH=$HOME/.local/bin:$PATH ;; esac
EOF
fi

if [ "$RAY_BOX_DOCKER" = 1 ]; then
  # Fedora's iptables uses the legacy backend, which the host kernel lacks, so Docker cannot make its NAT chain.
  if [ "$RAY_BOX_PACKAGE_MANAGER" = dnf ]; then
    alternatives --set iptables /usr/sbin/iptables-nft
  fi
  usermod -aG docker "$user"
  systemctl enable docker
  systemctl reset-failed docker || true
  systemctl restart docker
fi

if [ "$RAY_BOX_T3" = 1 ]; then
  home=$(getent passwd "$user" | cut -d: -f6)
  if ! ls "$home"/.t3/runtime/versions/*/t3 >/dev/null 2>&1; then
    runuser -l "$user" -c 'set -o pipefail; curl -fsSL https://t3.codes/install.sh | sh'
  fi
  cat >/etc/systemd/system/t3.service <<EOF
[Unit]
Description=T3 Code server
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
User=$user
WorkingDirectory=$home
Environment=PATH=$home/.local/bin:/usr/local/bin:/usr/bin:/bin
Environment=T3CODE_TELEMETRY_ENABLED=false T3CODE_OTEL_SDK_DISABLED=true
ExecStart=/bin/sh -c 'exec "\$(ls -d $home/.t3/runtime/versions/*/t3 | sort -V | tail -1)" serve --host 0.0.0.0 --port $RAY_BOX_T3_PORT --no-browser'
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable t3
  systemctl restart t3
fi
