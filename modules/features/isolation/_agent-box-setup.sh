#!/bin/bash
# Default setup of the agent box (Debian 13). The host runs it as root, at the first start and
# after each change, so every step must be safe to run again.
# Only /home survives ray-box rebuild, so state that must last lives there.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
port=3773

for _ in $(seq 60); do
  getent hosts deb.debian.org >/dev/null && break
  sleep 2
done

# A run cut off during an install leaves dpkg half done, with dependencies maybe missing.
dpkg --configure -a || true
apt-get update
apt-get install -f -y
apt-get install -y --no-install-recommends \
  ca-certificates curl gnupg git sudo openssh-client jq ripgrep unzip \
  build-essential python3 python3-venv nodejs npm \
  docker.io docker-cli chromium xvfb x11vnc

install -d -m 0755 /usr/share/keyrings
curl -fsSL https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg \
  -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl -fsSL https://pkgs.tailscale.com/stable/debian/trixie.tailscale-keyring.list \
  -o /etc/apt/sources.list.d/tailscale.list
apt-get update
apt-get install -y --no-install-recommends tailscale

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
systemctl enable docker tailscaled
systemctl restart docker tailscaled

if ! id agent >/dev/null 2>&1; then
  useradd --uid 1000 --create-home --shell /bin/bash agent
fi
usermod -aG sudo,docker agent
echo 'agent ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/agent
chmod 0440 /etc/sudoers.d/agent

npm install -g @openai/codex
if [ ! -x /home/agent/.local/bin/claude ]; then
  sudo -iu agent bash -c 'set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash'
fi
if ! ls /home/agent/.t3/runtime/versions/*/t3 >/dev/null 2>&1; then
  sudo -iu agent bash -c 'set -o pipefail; curl -fsSL https://t3.codes/install.sh | sh'
fi

cat >/etc/systemd/system/t3.service <<EOF
[Unit]
Description=T3 Code server
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
User=agent
WorkingDirectory=/home/agent
Environment=PATH=/home/agent/.local/bin:/usr/local/bin:/usr/bin:/bin
Environment=T3CODE_TELEMETRY_ENABLED=false T3CODE_OTEL_SDK_DISABLED=true
ExecStart=/bin/sh -c 'exec "\$(ls -d /home/agent/.t3/runtime/versions/*/t3 | sort -V | tail -1)" serve --host 0.0.0.0 --port $port --no-browser'
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable t3
systemctl restart t3
