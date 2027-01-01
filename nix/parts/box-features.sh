#!/usr/bin/env bash
# The guest commands in single quotes expand in the box, not here.
# shellcheck disable=SC2016
# Runs the features of a systemd kind (devTools, docker, t3 and the coding agents) through
# converge in a real Incus box. They download much more than the matrix, so CI runs this by hand.
# Usage: box-features.sh <matrix dir>, where the dir is a copy of `nix build .#boxMatrix`.
set -euo pipefail
m=$1/features
image=$(cat "$m/image")
u=$(cat "$m/user")
n=iso-matrix-features
d=/var/lib/ray-box

fail() {
  echo "FAIL features: $*" >&2
  exit 1
}
bx() {
  incus exec "$n" -- "$@"
}
as_user() {
  incus exec "$n" -- su -l "$u" -c "$1"
}

incus delete --force "$n" >/dev/null 2>&1 || true
if [ -z "${KEEP-}" ]; then
  trap 'incus delete --force "$n" >/dev/null 2>&1 || true' EXIT
fi
echo "== features: launch $image"
# The same settings that rayos gives a box with docker.
incus init "$image" "$n" \
  -c security.nesting=true \
  -c security.syscalls.intercept.mknod=true \
  -c security.syscalls.intercept.setxattr=true
incus start "$n"
booted=0
for _ in $(seq 120); do
  case $(bx systemctl is-system-running --wait 2>/dev/null || true) in running | degraded)
    booted=1
    break
    ;;
  esac
  sleep 1
done
[ "$booted" = 1 ] || fail "the box did not boot"
online=0
for _ in $(seq 120); do
  if bx awk '$2 == "00000000" { f = 1 } END { exit !f }' /proc/net/route; then
    online=1
    break
  fi
  sleep 1
done
[ "$online" = 1 ] || fail "the box has no default route"

echo "== features: converge"
bx sh -c 'rm -rf "$1/incoming" && mkdir -p "$1/incoming"' sh "$d"
incus file push -r "$m/a" "$n$d/incoming/" >/dev/null
bx sh -c 'rm -rf "$1/bundle" && mv "$1/incoming/"* "$1/bundle" && rmdir "$1/incoming"' sh "$d"
bx sh "$d/bundle/converge.sh" "$d/bundle" full || fail "converge failed"

bx docker run --rm hello-world >/dev/null || fail "docker cannot run a container"
bx id -nG "$u" | grep -qw docker || fail "$u is not in the docker group"
as_user 'XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user is-active --quiet t3code' || fail "the t3 service does not run"
bx sh -c '[ ! -e /etc/systemd/system/t3.service ]' || fail "the old t3 unit is still there"
as_user 't3 --version' | grep -q -- -nightly. || fail "t3 is not on the nightly channel"
# The T3 app offers an update only for a server with this mark.
bx curl -fsS http://127.0.0.1:3773/.well-known/t3/environment | jq -e '.capabilities.serverSelfUpdate == "boot-service"' >/dev/null ||
  fail "the T3 app cannot update this server"
as_user 'command -v claude' >/dev/null || fail "claude is not on the login PATH"
as_user 'command -v codex' >/dev/null || fail "codex is not on the login PATH"
as_user 'command -v git && command -v node' >/dev/null || fail "the dev tools are missing"

echo "== features: converge again does nothing new"
marks() {
  bx sh -c 'stat -c %y "$1/state/features.tsv" "$2/.local/state/ray-box/claude" "$2/.local/state/ray-box/codex"' \
    sh "$d" "/home/$u"
}
before=$(marks) || fail "a feature or tool marker is missing"
bx sh "$d/bundle/converge.sh" "$d/bundle" full || fail "the second converge failed"
[ "$(marks)" = "$before" ] || fail "the second converge ran the features or the tools again"

echo "PASS features"
