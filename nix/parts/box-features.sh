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
for _ in $(seq 120); do
  case $(bx systemctl is-system-running --wait 2>/dev/null || true) in running | degraded) break ;; esac
  sleep 1
done
for _ in $(seq 120); do
  bx awk '$2 == "00000000" { f = 1 } END { exit !f }' /proc/net/route && break
  sleep 1
done

echo "== features: converge"
bx sh -c "rm -rf $d/incoming && mkdir -p $d/incoming"
incus file push -r "$m/a" "$n$d/incoming/" >/dev/null
bx sh -c "rm -rf $d/bundle && mv $d/incoming/* $d/bundle"
bx sh "$d/bundle/converge.sh" "$d/bundle" full || fail "converge failed"

bx docker run --rm hello-world >/dev/null || fail "docker cannot run a container"
bx id -nG "$u" | grep -qw docker || fail "$u is not in the docker group"
bx systemctl is-active --quiet t3 || fail "the t3 service does not run"
as_user 'command -v claude' >/dev/null || fail "claude is not on the login PATH"
as_user 'command -v codex' >/dev/null || fail "codex is not on the login PATH"
as_user 'command -v git && command -v node' >/dev/null || fail "the dev tools are missing"

echo "== features: converge again does nothing new"
bx sh "$d/bundle/converge.sh" "$d/bundle" full || fail "the second converge failed"

echo "PASS features"
