# xbps adapter for converge.sh: Void.
# shellcheck shell=sh disable=SC2154 # tab, S and the s_* names come from converge.sh

# Configures packages that a cut-off run left unpacked.
pm_repair() {
  xbps-reconfigure -a
}

# xbps refuses other installs while xbps itself is out of date, so it updates first.
# Exit 17 means there was nothing to update.
pm_refresh() {
  xbps-install -S || return 1
  xbps-install -yu xbps
  rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 17 ]
}

pm_installed() {
  xbps-query "$1" >/dev/null 2>&1
}

pm_install() {
  xbps-install -y "$@"
}

pm_mark_explicit() {
  for p; do
    xbps-pkgdb -m manual "$p" || return 1
  done
}

# xbps-remove without -R, so dependencies stay.
pm_remove() {
  xbps-remove -y "$@"
}

pm_pin() {
  echo "ray-box: xbps has no version pin, use hold" >&2
  return 1
}
pm_unpin() {
  :
}

pm_hold() {
  xbps-pkgdb -m hold "$1"
}
# The hold lives in the package database, so a package that is gone has none.
pm_unhold() {
  pm_installed "$1" || return 0
  xbps-pkgdb -m unhold "$1"
}

# xbps takes a repository key that is already in its key folder with no question.
pm_source_add() {
  read_meta "$2" || return 1
  k=/var/db/xbps/keys/$s_keyname
  # A key that was there before rayos, such as Void's own, stays when the source goes.
  if [ -e "$k" ] && [ ! -s "$S/xbps-key-$1" ]; then
    [ "$(sum "$k")" = "$(sum "$2/key")" ] || return 1
  else
    write_source "$k" <"$2/key" || return 1
    printf '%s\n' "$s_keyname" >"$S/xbps-key-$1" || return 1
  fi
  printf 'repository=%s\n' "$s_uri" | write_source "/etc/xbps.d/ray-$1.conf"
}

pm_source_remove() {
  rm -f "/etc/xbps.d/ray-$1.conf" || return 1
  if [ -s "$S/xbps-key-$1" ]; then
    rm -f "/var/db/xbps/keys/$(cat "$S/xbps-key-$1")" "$S/xbps-key-$1"
  fi
}
