# apt adapter for converge.sh: Debian, Ubuntu and Devuan.
# shellcheck shell=sh disable=SC2154 # tab, S and the s_* names come from converge.sh
export DEBIAN_FRONTEND=noninteractive

# A run cut off during an install leaves dpkg half done, with dependencies maybe missing.
pm_repair() {
  dpkg --configure -a && apt-get install -f -y
}

pm_refresh() {
  apt-get update
}

pm_installed() {
  dpkg-query -W -f '${db:Status-Abbrev}' "$1" 2>/dev/null | grep -q '^.i'
}

pm_install() {
  n=$#
  for s; do
    case $s in *"$tab"*) s="${s%%"$tab"*}=${s#*"$tab"}" ;; esac
    set -- "$@" "$s"
  done
  shift "$n"
  # A pinned version below the one that is there is a downgrade.
  apt-get install -y --allow-downgrades --no-install-recommends "$@"
}

pm_mark_explicit() {
  [ "$#" -eq 0 ] || apt-mark manual "$@" >/dev/null
}

# dpkg, not apt-get, so a package that others need is refused instead of taking them along.
# No autoremove, so dependencies stay.
pm_remove() {
  dpkg --remove "$@"
}

pm_pin() {
  printf 'Package: %s\nPin: version %s\nPin-Priority: 1001\n' "$1" "$2" |
    write_source "/etc/apt/preferences.d/ray-$1"
}
pm_unpin() {
  rm -f "/etc/apt/preferences.d/ray-$1"
}

pm_hold() {
  apt-mark hold "$1" >/dev/null
}
pm_unhold() {
  apt-mark unhold "$1" >/dev/null
}

pm_source_add() {
  read_meta "$2" || return 1
  # apt reads an armored key only with the .asc name.
  if grep -q 'BEGIN PGP' "$2/key"; then ext=asc; else ext=gpg; fi
  signed=/etc/apt/keyrings/ray-$1.$ext
  write_source "$signed" <"$2/key" || return 1
  {
    printf 'Types: deb\nURIs: %s\nSuites: %s\n' "$s_uri" "$s_suites"
    [ "$s_components" = - ] || printf 'Components: %s\n' "$s_components"
    printf 'Signed-By: %s\n' "$signed"
  } | write_source "/etc/apt/sources.list.d/ray-$1.sources"
}

pm_source_remove() {
  rm -f "/etc/apt/sources.list.d/ray-$1.sources" "/etc/apt/keyrings/ray-$1.asc" "/etc/apt/keyrings/ray-$1.gpg"
}
