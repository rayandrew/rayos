# OpenRC backend for converge.sh.
# shellcheck shell=sh

init_reload() {
  :
}

init_svc_start() {
  rc-update add "ray-$1" default >/dev/null && rc-service "ray-$1" restart
}

init_svc_ensure() {
  rc-update show default | grep -q "^ *ray-$1 " || rc-update add "ray-$1" default >/dev/null || return 1
  [ "$2" = always ] || return 0
  rc-service "ray-$1" status >/dev/null 2>&1 || rc-service "ray-$1" restart
}

init_svc_remove() {
  rc-service "ray-$1" stop >/dev/null 2>&1 || true
  rc-update del "ray-$1" default >/dev/null 2>&1 || true
}
