# Signing keys of package sources, for converge.sh. rayos removes a key only when it added
# the key and no source uses it any more, so the distro's own keys and shared keys stay.
# S/keys/NAME.owned marks a key that rayos added. S/keys/src-SOURCE names the key of a source.
# After key_file, key_use and key_drop, KEY_FREED names a key that the caller must delete, or is empty.
# shellcheck shell=sh disable=SC2154,SC2034 # S comes from converge.sh, KEY_FREED goes to the adapters

# key_file SOURCE NAME DEST KEYFILE: puts the key file of a source in place.
key_file() {
  mkdir -p "$S/keys" || return 1
  if [ -e "$3" ] && [ ! -e "$S/keys/$2.owned" ]; then
    # A key that was there before rayos stays as it is, so a different one under its name fails.
    [ "$(sum "$3")" = "$(sum "$4")" ] || {
      echo "ray-box: $3 was there before rayos and differs from the key of source $1" >&2
      return 1
    }
  else
    write_source "$3" <"$4" || return 1
    : >"$S/keys/$2.owned"
  fi
  key_use "$1" "$2"
}

# key_use SOURCE NAME: records that the source uses the key NAME now.
key_use() {
  KEY_FREED=
  mkdir -p "$S/keys" || return 1
  old=$(cat "$S/keys/src-$1" 2>/dev/null) || old=
  printf '%s\n' "$2" >"$S/keys/src-$1" || return 1
  if [ -n "$old" ] && [ "$old" != "$2" ] && key_free "$old"; then KEY_FREED=$old; fi
  return 0
}

# key_drop SOURCE: the source is gone.
key_drop() {
  KEY_FREED=
  old=$(cat "$S/keys/src-$1" 2>/dev/null) || old=
  rm -f "$S/keys/src-$1"
  if [ -n "$old" ] && key_free "$old"; then KEY_FREED=$old; fi
  return 0
}

# key_free NAME: true, and the mark is gone, when rayos added the key and no source uses it.
key_free() {
  [ -e "$S/keys/$1.owned" ] || return 1
  for f in "$S"/keys/src-*; do
    [ -e "$f" ] && grep -qxF "$1" "$f" && return 1
  done
  rm -f "$S/keys/$1.owned"
}
