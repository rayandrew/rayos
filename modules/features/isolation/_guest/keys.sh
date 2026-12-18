# Signing keys of package sources, for converge.sh. rayos removes a key only when it added
# the key and no source uses it any more, so the distro's own keys and shared keys stay.
# S/keys/NAME.owned marks a key that rayos added. S/keys/src-SOURCE names the key of a source.
# shellcheck shell=sh disable=SC2154 # S comes from converge.sh

# key_file SOURCE NAME DEST KEYFILE: puts the key file of a source in place. The adapter calls
# key_use only after the source is written, so a failed add keeps the old key in use.
key_file() {
  mkdir -p "$S/keys" || return 1
  if [ -e "$3" ] && { [ ! -e "$S/keys/$2.owned" ] || key_used_by_other "$1" "$2"; }; then
    # A key that was there before rayos, or that another source put there, stays as it is.
    [ "$(sum "$3")" = "$(sum "$4")" ] || {
      echo "ray-box: $3 differs from the key of source $1, and rayos may not replace it" >&2
      return 1
    }
  else
    write_source "$3" <"$4" || return 1
    : >"$S/keys/$2.owned" || return 1
  fi
}

# key_use SOURCE NAME: records that the source uses the key NAME now.
key_use() {
  mkdir -p "$S/keys" && printf '%s\n' "$2" >"$S/keys/src-$1.new" && mv -f "$S/keys/src-$1.new" "$S/keys/src-$1"
}

# key_drop SOURCE: the source is gone.
key_drop() {
  rm -f "$S/keys/src-$1"
}

# key_used_by_other SOURCE NAME: true when a source other than SOURCE uses the key NAME.
key_used_by_other() {
  for f in "$S"/keys/src-*; do
    [ -e "$f" ] && [ "$f" != "$S/keys/src-$1" ] && grep -qxF "$2" "$f" && return 0
  done
  return 1
}

# key_sweep: deletes each key that rayos added and no source uses, with the adapter's
# pm_key_delete. A key that fails to go keeps its mark, so the next run tries again.
key_sweep() {
  rc=0
  for m in "$S"/keys/*.owned; do
    [ -e "$m" ] || continue
    name=$(basename "$m" .owned)
    key_used_by_other - "$name" && continue
    if pm_key_delete "$name"; then
      rm -f "$m"
    else
      echo "ray-box: removing the key $name failed" >&2
      rc=1
    fi
  done
  return "$rc"
}
