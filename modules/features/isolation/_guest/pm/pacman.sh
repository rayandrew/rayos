# pacman adapter for converge.sh: Arch.
# rayos keeps its settings in /etc/pacman.d/ray-box.conf, which pacman.conf includes in [options],
# and each source in its own file, which pacman.conf includes at the end.
# shellcheck shell=sh disable=SC2154 # tab, S and the s_* names come from converge.sh
RAY_PACMAN_CONF=/etc/pacman.d/ray-box.conf
RAY_PACMAN_HOLD=/etc/pacman.d/ray-box.hold

# converge holds its own lock, so a pacman lock left at this point is from a run that was cut off.
pm_repair() {
  rm -f /var/lib/pacman/db.lck
}

# Arch does not support a partial upgrade, so the install refreshes and upgrades in one step.
pm_refresh() {
  :
}

pm_installed() {
  pacman -Q "$1" >/dev/null 2>&1
}

pm_install() {
  pacman_include && pacman -Syu --needed --noconfirm "$@"
}

pm_mark_explicit() {
  [ "$#" -eq 0 ] || pacman -D --asexplicit "$@" >/dev/null
}

# pacman -R without -s, so dependencies stay.
pm_remove() {
  pacman -R --noconfirm "$@"
}

pm_pin() {
  echo "ray-box: pacman has no version pin, use hold" >&2
  return 1
}
pm_unpin() {
  :
}

pm_hold() {
  { cat "$RAY_PACMAN_HOLD" 2>/dev/null; printf '%s\n' "$1"; } | sort -u | write_source "$RAY_PACMAN_HOLD" &&
    pacman_conf
}
pm_unhold() {
  { grep -vxF "$1" "$RAY_PACMAN_HOLD" 2>/dev/null || true; } | write_source "$RAY_PACMAN_HOLD" &&
    pacman_conf
}

pacman_conf() {
  {
    if [ -s "$RAY_PACMAN_HOLD" ]; then
      printf 'IgnorePkg = %s\n' "$(tr '\n' ' ' <"$RAY_PACMAN_HOLD")"
    fi
  } | write_source "$RAY_PACMAN_CONF" && pacman_include
}

# Adds the Include line under [options] once.
pacman_include() {
  [ -e "$RAY_PACMAN_CONF" ] || : >"$RAY_PACMAN_CONF"
  grep -qxF "Include = $RAY_PACMAN_CONF" /etc/pacman.conf && return 0
  awk -v l="Include = $RAY_PACMAN_CONF" '{ print } $0 == "[options]" { print l }' /etc/pacman.conf |
    write_source /etc/pacman.conf
}

pm_source_add() {
  read_meta "$2" || return 1
  fpr=$s_fpr
  if [ "$fpr" = - ]; then
    fpr=$(gpg --with-colons --show-keys "$2/key" | awk -F: '$1 == "fpr" { print $10; exit }')
  fi
  # One case, so one key never gets two records.
  fpr=$(printf '%s' "$fpr" | tr 'a-f' 'A-F')
  [ -n "$fpr" ] || return 1
  if ! pacman-key --list-keys "$fpr" >/dev/null 2>&1; then
    # Mark first, so a key in the keyring always has its mark.
    mkdir -p "$S/keys" && : >"$S/keys/$fpr.owned" || return 1
    if ! pacman-key --add "$2/key"; then
      rm -f "$S/keys/$fpr.owned"
      return 1
    fi
  fi
  # Each run, so a key whose signing failed once still gets trusted.
  if [ -e "$S/keys/$fpr.owned" ]; then
    pacman-key --lsign-key "$fpr" >/dev/null 2>&1 || return 1
  fi
  key_use "$1" "$fpr" || return 1
  printf '[%s]\nSigLevel = Required\nServer = %s\n' "$1" "$s_uri" |
    write_source "/etc/pacman.d/ray-repo-$1.conf" || return 1
  grep -qxF "Include = /etc/pacman.d/ray-repo-$1.conf" /etc/pacman.conf && return 0
  { cat /etc/pacman.conf; printf 'Include = /etc/pacman.d/ray-repo-%s.conf\n' "$1"; } |
    write_source /etc/pacman.conf
}

pm_source_remove() {
  grep -vxF "Include = /etc/pacman.d/ray-repo-$1.conf" /etc/pacman.conf | write_source /etc/pacman.conf &&
    rm -f "/etc/pacman.d/ray-repo-$1.conf" || return 1
  key_drop "$1"
}

pm_key_delete() {
  pacman-key --delete "$1" >/dev/null 2>&1
}
