# apk adapter for converge.sh: Alpine.
# The world file (/etc/apk/world) lists the wanted packages, so a pin is a world entry NAME=VERSION.
# shellcheck shell=sh disable=SC2154 # tab, S and the s_* names come from converge.sh

pm_repair() {
  :
}

pm_refresh() {
  apk update
}

pm_installed() {
  apk info -e "$1" >/dev/null
}

pm_install() {
  n=$#
  for s; do
    case $s in *"$tab"*) s="${s%%"$tab"*}=${s#*"$tab"}" ;; esac
    set -- "$@" "$s"
  done
  shift "$n"
  apk add "$@"
}

# A package already in the world file keeps its entry, so a pin stays.
pm_mark_explicit() {
  for p; do
    awk -v p="$p" '{ sub(/[=<>~@].*/, "") } $0 == p { f = 1 } END { exit !f }' /etc/apk/world ||
      apk add "$p" || return 1
  done
}

# apk keeps a package that another wanted package needs, and drops only the dependencies
# that nothing else needs.
pm_remove() {
  apk del "$@"
}

pm_pin() {
  apk add "$1=$2"
}
# A package that is gone loses only its world line, so apk add does not bring it back.
pm_unpin() {
  if pm_installed "$1"; then
    apk add "$1"
  else
    awk -v p="$1" '{ x = $0; sub(/[=<>~].*/, "", x) } x != p' /etc/apk/world >/etc/apk/world.ray &&
      mv -f /etc/apk/world.ray /etc/apk/world
  fi
}

pm_hold() {
  echo "ray-box: apk has no hold, pin a version instead" >&2
  return 1
}
pm_unhold() {
  :
}

# Each source is a marker line and the repository line after it in /etc/apk/repositories.
# The key name is kept in the state, so removing the source also removes its key.
pm_source_add() {
  read_meta "$2" || return 1
  k=/etc/apk/keys/$s_keyname
  # A key that was there before rayos, such as Alpine's own, stays when the source goes.
  if [ -e "$k" ] && [ ! -s "$S/apk-key-$1" ]; then
    [ "$(sum "$k")" = "$(sum "$2/key")" ] || return 1
  else
    write_source "$k" <"$2/key" || return 1
    printf '%s\n' "$s_keyname" >"$S/apk-key-$1" || return 1
  fi
  line=$s_uri
  [ "$s_tag" = - ] || line="@$s_tag $s_uri"
  apk_without "$1" | awk -v m="# ray-box source $1" -v l="$line" '{ print } END { print m; print l }' |
    write_source /etc/apk/repositories
}

pm_source_remove() {
  if [ -s "$S/apk-key-$1" ]; then
    rm -f "/etc/apk/keys/$(cat "$S/apk-key-$1")" "$S/apk-key-$1"
  fi
  apk_without "$1" | write_source /etc/apk/repositories
}

apk_without() {
  awk -v m="# ray-box source $1" '
    skip { skip = 0; next }
    $0 == m { skip = 1; next }
    { print }
  ' /etc/apk/repositories
}
