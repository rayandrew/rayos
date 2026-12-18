# runit backend for converge.sh: Void, where a link in /var/service turns a service on.
# shellcheck shell=sh

init_reload() {
  :
}

# runsvdir looks for new links every 5 seconds, so wait for the supervisor before sv.
runit_wait() {
  i=0
  until sv status "/var/service/ray-$1" >/dev/null 2>&1; do
    i=$((i + 1))
    [ "$i" -lt 30 ] || return 1
    sleep 1
  done
}

init_svc_start() {
  ln -sfn "/etc/sv/ray-$1" "/var/service/ray-$1" && runit_wait "$1" && sv restart "/var/service/ray-$1"
}

init_svc_ensure() {
  [ -L "/var/service/ray-$1" ] || ln -sfn "/etc/sv/ray-$1" "/var/service/ray-$1" || return 1
  [ "$2" = always ] || return 0
  runit_wait "$1" || return 1
  sv status "/var/service/ray-$1" | grep -q '^run:' || sv up "/var/service/ray-$1"
}

# The supervisor writes its own files into the service folder, so the folder goes as a whole.
init_svc_remove() {
  # Unlink first, so runsvdir does not start a new supervisor after sv exit.
  rm -f "/var/service/ray-$1" || return 1
  sv down "/etc/sv/ray-$1" >/dev/null 2>&1 || true
  sv exit "/etc/sv/ray-$1" >/dev/null 2>&1 || true
  # Wait for the supervisor to exit, or it writes into the folder while rm runs.
  i=0
  while sv status "/etc/sv/ray-$1" >/dev/null 2>&1; do
    i=$((i + 1))
    [ "$i" -lt 30 ] || return 1
    sleep 1
  done
  rm -rf "/etc/sv/ray-$1"
}
