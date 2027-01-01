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
    # libpam-systemd starts the user manager that runs T3.
    base=(ca-certificates curl sudo libpam-systemd)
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
  t3_setup=$(mktemp)
  cat >"$t3_setup" <<'EOF'
set -euo pipefail
step=$1 channel=$2 port=$3
home=$HOME/.t3
# An update from the app moves the service but not the t3 command, so ask the service first.
find_t3() {
  local active
  active=$(sed -n 's/.*"activeVersion": *"\([^"]*\)".*/\1/p' "$home/runtime/service-state.json" 2>/dev/null | head -n 1) || true
  t3=$home/runtime/versions/$active/t3
  [ -n "$active" ] && [ -x "$t3" ] || t3=$HOME/.local/bin/t3
}
find_t3

if [ "$step" = prepare ]; then
  if [ ! -x "$t3" ]; then
    curl -fsSL https://t3.codes/install.sh | T3CODE_CHANNEL=$channel sh
  fi
  case $("$t3" --version) in
    *-nightly.*) now=nightly ;;
    *-preview.*) now=preview ;;
    *) now=stable ;;
  esac
  [ "$now" != "$channel" ] || exit 0
  out=$("$t3" update --channel "$channel" --yes 2>&1) && exit 0
  printf '%s\n' "$out" >&2
  # An older T3 cannot read a newer database, so stay until the channel catches up.
  case $out in
    *"is older than the installed"*) echo "ray-box: T3 stays on $now, because the newest $channel is older. Later, run in the box: ~/.local/bin/t3 update --channel $channel --yes" >&2 ;;
    *) exit 1 ;;
  esac
  exit 0
fi

env=$home/service.env
keys='T3CODE_HOST|T3CODE_PORT|T3CODE_TELEMETRY_ENABLED|T3CODE_OTEL_SDK_DISABLED'
mkdir -p "$home"
touch "$env"
new=$(
  grep -vE "^($keys)=" "$env" || true
  printf '%s\n' T3CODE_HOST=0.0.0.0 "T3CODE_PORT=$port" \
    T3CODE_TELEMETRY_ENABLED=false T3CODE_OTEL_SDK_DISABLED=true
)
restart=0
if [ "$new" != "$(cat "$env")" ]; then
  tmp=$(mktemp "$env.XXXXXX")
  printf '%s\n' "$new" >"$tmp"
  mv "$tmp" "$env"
  restart=1
fi
"$t3" service install
if [ "$restart" = 1 ]; then
  "$t3" service restart
fi
for _ in $(seq 60); do
  curl -fsS -o /dev/null "http://127.0.0.1:$port/" 2>/dev/null && exit 0
  sleep 1
done
echo "ray-box: T3 does not answer on port $port" >&2
exit 1
EOF
  chmod 0644 "$t3_setup"
  t3_step() { runuser -l "$user" -c "bash $t3_setup $1 $RAY_BOX_T3_CHANNEL $RAY_BOX_T3_PORT"; }
  # T3 runs as a user service with no login session. The mark is on the root disk, so a rebuild loses it.
  loginctl enable-linger "$user"
  # Linger starts the user manager in the background, and T3 does not wait for it.
  systemctl start "user@$(id -u "$user").service"
  t3_step prepare
  # Older rayos ran T3 in this unit, which the T3 app cannot update.
  if [ -e /etc/systemd/system/t3.service ]; then
    systemctl disable --now t3.service
    rm /etc/systemd/system/t3.service
    systemctl daemon-reload
  fi
  t3_step start
  rm -f "$t3_setup"
fi
