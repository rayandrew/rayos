# systemd backend for converge.sh.
# shellcheck shell=sh

init_reload() {
  systemctl daemon-reload
}

init_svc_start() {
  systemctl enable "ray-$1.service" && systemctl restart "ray-$1.service"
}

init_svc_ensure() {
  systemctl is-enabled --quiet "ray-$1.service" || systemctl enable "ray-$1.service" || return 1
  [ "$2" = always ] || return 0
  systemctl is-active --quiet "ray-$1.service" || systemctl start "ray-$1.service"
}

init_svc_remove() {
  systemctl disable --now "ray-$1.service" 2>/dev/null || true
}
