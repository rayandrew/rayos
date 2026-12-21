#!/usr/bin/env bash
# The guest commands in single quotes expand in the box, not here.
# shellcheck disable=SC2016
# Runs one OS kind through converge in a real Incus box and checks that rayos adds, repairs
# and removes only what it owns. It needs incus and the internet, and no Nix.
# Usage: box-matrix.sh <kind> <matrix dir>, where the dir is a copy of `nix build .#boxMatrix`.
set -euo pipefail
kind=$1
m=$2/$kind
image=$(cat "$m/image")
init=$(cat "$m/init")
pm=$(cat "$m/pm")
u=$(cat "$m/user")
n=iso-matrix-$kind
d=/var/lib/ray-box

fail() {
  echo "FAIL $kind: $*" >&2
  # A failed download is most often the network, so show what the box sees.
  gsh 'cat /etc/resolv.conf; ip addr show eth0; ip route; ip -6 route
    for t in A AAAA; do nslookup -type=$t dl-cdn.alpinelinux.org; done' >&2 || true
  exit 1
}
step() {
  echo "== $kind: $*"
}
bx() {
  incus exec "$n" -- "$@"
}
# Runs a guest shell command with the arguments after it as $1, $2 and so on.
gsh() {
  local cmd=$1
  shift
  incus exec "$n" -- sh -c "$cmd" sh "$@"
}

has_pkg() {
  case $pm in
    apt) gsh 'dpkg-query -W -f "\${db:Status-Abbrev}" "$1" 2>/dev/null | grep -q "^.i"' "$1" ;;
    apk) bx apk info -e "$1" >/dev/null ;;
    dnf) bx rpm -q "$1" >/dev/null 2>&1 ;;
    pacman) bx pacman -Q "$1" >/dev/null 2>&1 ;;
    xbps) bx xbps-query "$1" >/dev/null 2>&1 ;;
  esac
}
held() {
  case $pm in
    apt) bx apt-mark showhold | grep -qx "$1" ;;
    dnf) bx dnf versionlock list 2>/dev/null | grep -qw "$1" ;;
    pacman) gsh 'grep -q "^IgnorePkg = .*\b$1\b" /etc/pacman.d/ray-box.conf' "$1" ;;
    xbps) bx xbps-query -p hold "$1" | grep -q yes ;;
    *) return 1 ;;
  esac
}
# Does the matrix source of this package manager exist? See `sources` in box-matrix.nix.
has_source() {
  case $pm in
    apt) bx test -e /etc/apt/sources.list.d/ray-tailscale.sources ;;
    dnf) bx test -e /etc/yum.repos.d/ray-tailscale.repo ;;
    pacman) bx test -e /etc/pacman.d/ray-repo-archzfs.conf ;;
    apk) bx grep -qx '# ray-box source testing' /etc/apk/repositories ;;
    xbps) bx test -e /etc/xbps.d/ray-nonfree.conf ;;
  esac
}
# The distro's own key, which the apk and xbps sources use and which must outlive them.
own_key() {
  case $pm in
    apk) echo /etc/apk/keys/alpine-devel@lists.alpinelinux.org-6165ee59.rsa.pub ;;
    xbps) echo /var/db/xbps/keys/60:ae:0c:d6:f0:95:17:80:bc:93:46:7a:89:af:a3:2d.plist ;;
  esac
}
# The version the mirror offers now, so the pin test never names a version that is gone.
candidate() {
  case $pm in
    apt) gsh 'apt-cache policy "$1" | awk "/Candidate:/ { print \$2 }"' "$1" ;;
    apk) gsh 'apk policy "$1" | sed -n "2s/^ *\(.*\):$/\1/p"' "$1" ;;
    dnf) gsh 'dnf -q repoquery --latest-limit=1 --qf "%{evr}\n" "$1" | tail -1' "$1" ;;
  esac
}
pinned() {
  case $pm in
    apt) bx test -e "/etc/apt/preferences.d/ray-$1" ;;
    apk) gsh 'grep -q "^$1=" /etc/apk/world' "$1" ;;
    dnf) bx dnf versionlock list 2>/dev/null | grep -qw "$1" ;;
  esac
}
# Is a process with this command line running?
running() {
  gsh 'for p in /proc/[0-9]*; do
    case "$(tr "\0" " " <"$p/cmdline" 2>/dev/null)" in "$1"*) exit 0 ;; esac
  done; exit 1' "$1"
}
wait_running() {
  for _ in $(seq 30); do
    running "$1" && return 0
    sleep 1
  done
  return 1
}
# The pid of the web service, or nothing.
web_pid() {
  gsh 'for p in /proc/[0-9]*; do
    [ "$(tr "\0" " " <"$p/cmdline" 2>/dev/null)" = "/bin/sleep 1000000 " ] && echo "${p#/proc/}"
  done; true' | head -1
}
wait_web() {
  for _ in $(seq 40); do
    [ -n "$(web_pid)" ] && return 0
    sleep 1
  done
  return 1
}
wait_boot() {
  for _ in $(seq 60); do
    bx true 2>/dev/null && break
    sleep 1
  done
  if [ "$init" = systemd ]; then
    # Early in the boot systemctl cannot reach systemd yet, so ask again.
    for _ in $(seq 120); do
      case $(bx systemctl is-system-running --wait 2>/dev/null || true) in running | degraded) break ;; esac
      sleep 1
    done
  fi
  for _ in $(seq 120); do
    bx awk '$2 == "00000000" { f = 1 } END { exit !f }' /proc/net/route && break
    sleep 1
  done
}
push() {
  gsh 'rm -rf "$1/incoming" && mkdir -p "$1/incoming"' "$d"
  incus file push -r "$m/$1" "$n$d/incoming/" >/dev/null
  gsh 'rm -rf "$1/bundle" && mv "$1/incoming/"* "$1/bundle" && rmdir "$1/incoming"' "$d"
}
converge() {
  bx sh "$d/bundle/converge.sh" "$d/bundle" "${1-full}"
}
stop_web() {
  case $init in
    systemd) bx systemctl stop ray-web.service ;;
    openrc) bx rc-service ray-web stop ;;
    runit) bx sv down /var/service/ray-web ;;
    sysvinit) bx /etc/init.d/ray-web stop ;;
  esac
}
unit_file() {
  case $init in
    systemd) echo /etc/systemd/system/ray-web.service ;;
    openrc | sysvinit) echo /etc/init.d/ray-web ;;
    runit) echo /etc/sv/ray-web/run ;;
  esac
}

incus delete --force "$n" >/dev/null 2>&1 || true
# KEEP=1 keeps the box after a run, to look into a failure.
if [ -z "${KEEP-}" ]; then
  trap 'incus delete --force "$n" >/dev/null 2>&1 || true' EXIT
fi
step "launch $image"
incus init "$image" "$n"
incus config device add "$n" tun unix-char path=/dev/net/tun >/dev/null
incus start "$n"
wait_boot

# The Arch image lists one mirror, so a slow day there fails the test, not the code.
if [ "$pm" = pacman ]; then
  gsh 'printf "Server = https://geo.mirror.pkgbuild.com/\$repo/os/\$arch\n%s\n" "$(cat /etc/pacman.d/mirrorlist)" >/etc/pacman.d/mirrorlist.new && mv /etc/pacman.d/mirrorlist.new /etc/pacman.d/mirrorlist'
fi

key_before=
if [ -n "$(own_key)" ]; then
  key_before=$(bx sha256sum "$(own_key)") || fail "the image lacks the distro key $(own_key)"
fi

# Things that were there before rayos.
gsh 'echo mine >/etc/ray-clash; echo keep >/etc/ray-unmanaged'
image_bash=0
if has_pkg bash; then image_bash=1; fi

step "converge a"
push a
if converge; then
  fail "converge a must report the file it did not write"
fi
has_pkg jq || fail "jq is not installed"
has_pkg tree || fail "tree is not installed"
if [ "$pm" != apk ]; then
  held jq || fail "jq is not held"
fi
[ "$(bx cat /etc/ray-matrix)" = a ] || fail "/etc/ray-matrix has the wrong text"
[ "$(bx cat /etc/ray-clash)" = mine ] || fail "converge replaced a file it did not write"
# With the file gone, the next converge writes it and owns it.
bx rm /etc/ray-clash
bx id -nG rmuser | grep -qw rmgroup || fail "rmuser is not in rmgroup"
bx su -l -s /bin/sh "$u" -c 'sudo -n true' || fail "$u has no sudo"
[ "$(bx cat "/home/$u/hello")" = hi ] || fail "the hello tool did not run as $u"
has_source || fail "the $pm source is missing"
if [ "$pm" = pacman ]; then
  bx pacman-key --list-keys DDF7DB817396A49B2A2723F7403BD972F75D9D76 >/dev/null 2>&1 ||
    fail "the pacman source key is missing"
fi
if [ "$init" != systemd ]; then
  wait_running /usr/sbin/tailscaled || fail "tailscaled does not run"
fi
wait_web || fail "the web service does not run"
pid=$(web_pid)
[ "$(bx stat -c %U "/proc/$pid")" = "$u" ] || fail "the web service does not run as $u"
gsh 'tr "\0" "\n" <"/proc/$1/environ" | grep -qx RAY_MATRIX=1' "$pid" || fail "the web service lacks its environment"

if [ "$init" != sysvinit ]; then
  step "crash restart"
  gsh 'kill -9 "$1"' "$pid"
  sleep 3
  wait_web || fail "the web service did not restart after a crash"
  [ "$(web_pid)" != "$pid" ] || fail "the web service has the same pid after a crash"

  step "drift repairs a stopped service"
  stop_web
  sleep 2
  [ -z "$(web_pid)" ] || fail "the web service did not stop"
fi
step "drift repairs files"
bx rm /etc/ray-matrix
gsh 'echo edited >>"$1"' "$(unit_file)"
converge drift || fail "converge drift failed"
[ "$(bx cat /etc/ray-matrix)" = a ] || fail "drift did not put back /etc/ray-matrix"
[ "$(bx cat /etc/ray-clash)" = rayos ] || fail "drift did not write /etc/ray-clash"
gsh '! grep -q edited "$1"' "$(unit_file)" || fail "drift did not put back the unit file"
if [ "$init" != sysvinit ]; then
  wait_web || fail "drift did not start the stopped service"
fi

step "reboot"
# Void's runit does not stop on the Incus shutdown signal, so it needs a forced restart.
incus restart --timeout 30 "$n" || incus restart --force "$n"
wait_boot
wait_web || fail "the web service did not start after a reboot"

step "converge b"
push b
converge || fail "converge b failed"
if has_pkg tree; then fail "prune left tree, which rayos installed"; fi
has_pkg jq || fail "jq is gone, but it is still listed"
if held jq; then fail "jq is still held"; fi
if [ "$image_bash" = 1 ] && ! has_pkg bash; then
  fail "prune removed bash, which the image had"
fi
bx test ! -e /etc/ray-matrix || fail "/etc/ray-matrix is still there"
bx test ! -e /etc/ray-clash || fail "/etc/ray-clash is still there"
[ "$(bx cat /etc/ray-unmanaged)" = keep ] || fail "/etc/ray-unmanaged changed"
[ "$(gsh 'awk -F: "\$1 == \"rmuser\" { print \$8 }" /etc/shadow')" = 1 ] || fail "rmuser is not locked"
bx id "$u" >/dev/null || fail "the login user is gone"
bx test ! -e "$(unit_file)" || fail "the web unit file is still there"
sleep 2
[ -z "$(web_pid)" ] || fail "the web service still runs"
if running /usr/sbin/tailscaled; then fail "tailscaled still runs"; fi
if has_source; then fail "the $pm source is still there"; fi
if [ -n "$key_before" ]; then
  [ "$(bx sha256sum "$(own_key)")" = "$key_before" ] || fail "the source changed or took the distro's own key"
fi
if [ "$pm" = pacman ] && bx pacman-key --list-keys DDF7DB817396A49B2A2723F7403BD972F75D9D76 >/dev/null 2>&1; then
  fail "the pacman source key is still there"
fi

case $pm in apt | apk | dnf)
  step "pin a version"
  ver=$(candidate tree)
  [ -n "$ver" ] || fail "no candidate version of tree"
  # The pin bundle is bundle b with tree pinned, so going back to b unpins and prunes it.
  gsh 'rm -rf "$1/pin" && cp -r "$1/bundle" "$1/pin" && printf "tree\t%s\t0\n" "$2" >>"$1/pin/packages.tsv"' "$d" "$ver"
  bx sh "$d/pin/converge.sh" "$d/pin" full || fail "converge with a pin failed"
  has_pkg tree || fail "the pinned tree is not installed"
  pinned tree || fail "tree is not pinned"
  case $pm in
    apt) [ "$(bx dpkg-query -W -f '${Version}' tree)" = "$ver" ] || fail "tree is not at $ver" ;;
    apk)
      bx grep -qx "tree=$ver" /etc/apk/world || fail "the world file does not pin tree=$ver"
      bx apk list -I tree | awk -v v="tree-$ver" '$1 == v { f = 1 } END { exit !f }' || fail "tree $ver is not installed"
      ;;
    # rpm leaves out the epoch when it is 0.
    dnf) [ "$(bx rpm -q --qf '%{evr}' tree)" = "${ver#0:}" ] || fail "tree is not at $ver" ;;
  esac
  converge || fail "converge b after the pin failed"
  if pinned tree; then fail "tree is still pinned"; fi
  if has_pkg tree; then fail "prune left the pinned tree"; fi
  ;;
esac

echo "PASS $kind"
