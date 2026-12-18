# sysvinit backend for converge.sh: Devuan. sysvinit has no supervisor, so rayos never restarts
# a service that stopped by itself.
# shellcheck shell=sh

init_reload() {
  :
}

init_svc_start() {
  update-rc.d "ray-$1" defaults >/dev/null && "/etc/init.d/ray-$1" restart
}

init_svc_ensure() {
  ls /etc/rc2.d/S*"ray-$1" >/dev/null 2>&1 || update-rc.d "ray-$1" defaults >/dev/null
}

init_svc_remove() {
  "/etc/init.d/ray-$1" stop >/dev/null 2>&1 || true
  update-rc.d -f "ray-$1" remove >/dev/null 2>&1 || true
}
