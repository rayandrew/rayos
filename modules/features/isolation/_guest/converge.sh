#!/bin/sh
# The adapters call write_source and read_meta and read the s_* names.
# shellcheck disable=SC2329,SC2034
# Brings a box in line with its bundle. The host pushes the bundle and runs this as root.
# Usage: converge.sh <bundle> [full|drift]
#   full   sources, packages, groups, users, files, services, features, tools
#   drift  files and services only, with no package work, for the daily check
#
# rayos changes only what it owns. The record of what it owns lives in /var/lib/ray-box/state
# on the root disk, so a ray-box rebuild (a fresh root) starts with an empty record.
#
# Package adapters (lib/pm/<pm>.sh) define:
#   pm_repair                 finish a run that was cut off
#   pm_refresh                update the package lists
#   pm_installed NAME         0 if NAME is installed
#   pm_install SPEC...        install, where SPEC is NAME or NAME<TAB>VERSION
#   pm_mark_explicit [NAME...] mark as wanted, so no autoremove takes them
#   pm_remove NAME...         remove these packages by name, never their unrelated dependencies
#   pm_pin NAME VERSION / pm_unpin NAME     keep an exact version (apt, apk, dnf)
#   pm_hold NAME / pm_unhold NAME           keep the installed version (apt, dnf, pacman, xbps)
#   pm_source_add NAME DIR    write the source from DIR/meta and DIR/key, through write_source
#   pm_source_remove NAME     remove the source
# Init backends (lib/init/<init>.sh) define:
#   init_svc_start NAME       enable at boot and (re)start ray-NAME
#   init_svc_ensure NAME RESTART  keep ray-NAME on at boot, and start it if RESTART is always
#   init_svc_remove NAME      stop ray-NAME, disable it at boot and remove what the init added
#   init_reload               reread service files, after a change
# converge calls each function with || after it, so the shell does not stop on an error
# inside it. Each function joins its steps with && and returns the status of the step that failed.
set -eu

B=$1
MODE=${2-full}
LIB=$B/lib
S=/var/lib/ray-box/state
SVC=/var/lib/ray-box/services
# shellcheck source=/dev/null
. "$B/env"
: "${KIND:?}" "${PM:?}" "${INIT:?}" "${BOX_USER:?}" "${PRUNE:?}"
# shellcheck source=/dev/null
. "$LIB/pm/$PM.sh"
# shellcheck source=/dev/null
. "$LIB/init/$INIT.sh"
# shellcheck source=/dev/null
. "$LIB/users.sh"
# shellcheck source=/dev/null
. "$LIB/keys.sh"

failed=0
fail() {
  echo "ray-box: $*" >&2
  failed=1
}
tab=$(printf '\t')

# One run at a time, also with the daily check.
lock=/run/ray-box.lock
i=0
until mkdir "$lock" 2>/dev/null; do
  i=$((i + 1))
  [ "$i" -lt 600 ] || {
    echo "ray-box: another converge holds $lock" >&2
    exit 1
  }
  sleep 1
done
trap 'rmdir "$lock"' EXIT INT TERM

mkdir -p "$S" "$S/backup" "$S/services" "$SVC" /var/log/ray
for f in sources packages groups users files services features; do
  [ -e "$S/$f.tsv" ] || : >"$S/$f.tsv"
done

# Column $2 of the line in file $3 whose first column is $1.
# The key goes through the environment, because awk -v reads backslashes as escapes.
field() {
  k=$1 c=$2 awk -F '\t' '$1 == ENVIRON["k"] { print $ENVIRON["c"]; exit }' "$3"
}
has() {
  k=$1 awk -F '\t' '$1 == ENVIRON["k"] { f = 1 } END { exit !f }' "$2"
}
sum() {
  sha256sum "$1" | cut -d' ' -f1
}

# Writes SRC to DEST with mode and owner, through a temp file and a rename.
put() {
  src=$1 dest=$2 mode=$3 owner=$4
  mkdir -p "$(dirname "$dest")"
  tmp=$dest.ray-box.$$
  if ! { cp "$src" "$tmp" && chmod "$mode" "$tmp" && chown "$owner" "$tmp" && mv -f "$tmp" "$dest"; }; then
    rm -f "$tmp"
    return 1
  fi
}

# Writes stdin to DEST with MODE when it differs. A change asks for a package list refresh
# through a flag file, because a caller in a pipe runs in a subshell.
write_source() {
  ws=$S/write.$$
  cat >"$ws" || return 1
  if [ "$(sum "$ws")" = "$(sum "$1" 2>/dev/null || echo -)" ]; then
    rm -f "$ws"
    return 0
  fi
  if put "$ws" "$1" "${2-0644}" root:root; then
    rm -f "$ws"
    : >"$S/refresh"
  else
    rm -f "$ws"
    return 1
  fi
}

# Reads DIR/meta into s_uri, s_suites, s_components, s_tag, s_keyname and s_fpr. "-" means unset.
read_meta() {
  IFS="$tab" read -r s_uri s_suites s_components s_tag s_keyname s_fpr <"$1/meta"
}

converge_sources() {
  next=$S/sources.next
  : >"$next"
  swept=1
  for d in "$B"/sources/*/; do
    [ -d "$d" ] || continue
    n=$(basename "$d")
    if pm_source_add "$n" "$d"; then
      printf '%s\n' "$n" >>"$next"
    else
      fail "source $n failed"
      # A half-done add may use a key that no record names yet, so no key goes this run.
      swept=0
      # Keep the old record, so the source is not taken for a removed one.
      if has "$n" "$S/sources.tsv"; then printf '%s\n' "$n" >>"$next"; fi
    fi
  done
  while IFS="$tab" read -r n _; do
    [ -n "$n" ] || continue
    has "$n" "$next" && continue
    [ -d "$B/sources/$n" ] && continue
    if pm_source_remove "$n"; then
      : >"$S/refresh"
    else
      fail "removing source $n failed"
      printf '%s\n' "$n" >>"$next"
    fi
  done <"$S/sources.tsv"
  mv -f "$next" "$S/sources.tsv"
  [ "$swept" = 0 ] || key_sweep || fail "removing an unused source key failed"
}


# packages.tsv in the state: name, owned, version, hold.
# rayos owns a package that it installed. A package that was there before is never owned.
converge_packages() {
  next=$S/packages.next
  want=$S/packages.want
  : >"$next"
  : >"$want"
  while IFS="$tab" read -r n v h; do
    [ -n "$n" ] || continue
    if has "$n" "$S/packages.tsv"; then
      owned=$(field "$n" 2 "$S/packages.tsv")
    elif pm_installed "$n"; then
      owned=0
    else
      owned=1
    fi
    # A pinned package goes to the install too, which moves it to the pinned version.
    if [ "$v" != - ]; then
      printf '%s\t%s\n' "$n" "$v" >>"$want"
    elif ! pm_installed "$n"; then
      printf '%s\n' "$n" >>"$want"
    fi
    printf '%s\t%s\t%s\t%s\n' "$n" "$owned" "$v" "$h" >>"$next"
  done <"$B/packages.tsv"

  # Pins first, so the install takes the pinned version.
  # saved gets what the box has, so an unpin or unhold that failed runs again next time.
  saved=$S/packages.saved
  : >"$saved"
  while IFS="$tab" read -r n owned v h; do
    [ -n "$n" ] || continue
    pv=$(field "$n" 3 "$S/packages.tsv")
    ph=$(field "$n" 4 "$S/packages.tsv")
    sv=$v sh=$h
    if [ -n "$pv" ] && [ "$pv" != - ] && [ "$pv" != "$v" ] && ! pm_unpin "$n"; then
      fail "unpin $n failed"
      [ "$v" != - ] || sv=$pv
    fi
    # Before the pin, because dnf keeps both in one version lock.
    if [ "$ph" = 1 ] && [ "$h" != 1 ] && ! pm_unhold "$n"; then
      fail "unhold $n failed"
      sh=1
    fi
    if [ "$v" != - ]; then pm_pin "$n" "$v" || fail "pin $n failed"; fi
    printf '%s\t%s\t%s\t%s\n' "$n" "$owned" "$sv" "$sh" >>"$saved"
  done <"$next"

  if [ -s "$want" ] || [ -e "$S/refresh" ]; then
    if pm_refresh; then rm -f "$S/refresh"; else fail "package list refresh failed"; fi
  fi
  if [ -s "$want" ]; then
    # One spec per line, and one install for all, so the package manager solves them together.
    old_ifs=$IFS
    IFS='
'
    # shellcheck disable=SC2046
    pm_install $(cat "$want") || fail "package install failed"
    IFS=$old_ifs
  fi
  there=
  while IFS="$tab" read -r n _; do
    [ -n "$n" ] || continue
    if pm_installed "$n"; then there="$there $n"; fi
  done <"$next"
  # shellcheck disable=SC2086
  pm_mark_explicit $there || fail "marking packages failed"
  while IFS="$tab" read -r n _ _ h; do
    [ -n "$n" ] || continue
    if [ "$h" = 1 ]; then pm_hold "$n" || fail "hold $n failed"; fi
  done <"$next"

  # Packages that left the list: drop their pin and hold, and on prune remove the owned ones.
  # A record whose step failed stays in the state, so the next run tries again.
  keep=$S/packages.keep
  pruning=$S/packages.pruning
  : >"$keep"
  : >"$pruning"
  prune=
  while IFS="$tab" read -r n owned v h; do
    [ -n "$n" ] || continue
    has "$n" "$next" && continue
    if [ "$v" != - ]; then
      if pm_unpin "$n"; then v=-; else fail "unpin $n failed"; fi
    fi
    if [ "$h" = 1 ]; then
      if pm_unhold "$n"; then h=0; else fail "unhold $n failed"; fi
    fi
    rec=$(printf '%s\t%s\t%s\t%s' "$n" "$owned" "$v" "$h")
    # apt and pacman keep pins and holds in their own files, which outlive the package.
    if { [ "$v" != - ] || [ "$h" = 1 ]; } && { [ "$PM" = apt ] || [ "$PM" = pacman ]; }; then
      printf '%s\n' "$rec" >>"$keep"
    fi
    # Elsewhere a removal takes its pin and hold along, and a package that is gone has none.
    # apk and xbps cannot unpin or unhold such a package, so waiting for that never ends.
    if ! pm_installed "$n"; then
      continue
    elif [ "$owned" = 1 ] && [ "$PRUNE" = 1 ]; then
      prune="$prune $n"
      printf '%s\n' "$rec" >>"$pruning"
    elif [ "$v" != - ] || [ "$h" = 1 ]; then
      printf '%s\n' "$rec" >>"$keep"
    fi
  done <"$S/packages.tsv"
  if [ -n "$prune" ]; then
    # shellcheck disable=SC2086
    if ! pm_remove $prune; then
      fail "removing$prune failed"
      cat "$pruning" >>"$keep"
    fi
  fi
  sort -u "$keep" >>"$saved"
  rm -f "$want" "$keep" "$pruning" "$next"
  mv -f "$saved" "$S/packages.tsv"
}


converge_groups() {
  while IFS="$tab" read -r n gid sys; do
    [ -n "$n" ] || continue
    if getent group "$n" >/dev/null; then continue; fi
    u_group_add "$n" "$gid" "$sys" || {
      fail "group $n failed"
      continue
    }
    printf '%s\n' "$n" >>"$S/groups.tsv"
  done <"$B/groups.tsv"
}

# users.tsv in the state: the users rayos created. Others are never changed.
converge_users() {
  while IFS="$tab" read -r n uid grp extra home shell sys sudo; do
    [ -n "$n" ] || continue
    if id "$n" >/dev/null 2>&1; then
      if ! has "$n" "$S/users.tsv" && [ "$n" != "$BOX_USER" ]; then
        echo "ray-box: user $n was there before, so rayos leaves it as it is" >&2
        continue
      fi
      u_user_update "$n" "$extra" "$shell" || fail "user $n update failed"
    else
      u_user_add "$n" "$uid" "$grp" "$extra" "$home" "$shell" "$sys" || {
        fail "user $n failed"
        continue
      }
      printf '%s\n' "$n" >>"$S/users.tsv"
    fi
    u_unlock "$n" || true
    u_sudo "$n" "$sudo" || fail "root rights for $n failed"
  done <"$B/users.tsv"
  # A user that left the set is locked and keeps its home.
  next=$S/users.next
  : >"$next"
  while IFS="$tab" read -r n _; do
    [ -n "$n" ] || continue
    if has "$n" "$B/users.tsv"; then
      printf '%s\n' "$n" >>"$next"
      continue
    fi
    u_lock "$n" || fail "lock $n failed"
    u_sudo "$n" 0 || true
    printf '%s\n' "$n" >>"$next"
  done <"$S/users.tsv"
  sort -u "$next" >"$S/users.tsv"
  rm -f "$next"
}

# files.tsv in the state: path, sha of what rayos wrote, backup or -.
converge_files() {
  next=$S/files.next
  : >"$next"
  while IFS="$tab" read -r path mode user group replace payload; do
    [ -n "$path" ] || continue
    src=$B/files/$payload
    want=$(sum "$src")
    backup=$(field "$path" 3 "$S/files.tsv")
    [ -n "$backup" ] || backup=-
    if [ -e "$path" ] || [ -L "$path" ]; then
      have=$(sum "$path" 2>/dev/null || echo -)
      if has "$path" "$S/files.tsv"; then
        wrote=$(field "$path" 2 "$S/files.tsv")
        if [ "$have" != "$wrote" ] && [ "$have" != "$want" ] && [ "$replace" != 1 ]; then
          fail "$path changed since rayos wrote it; set replaceExisting to replace it"
          printf '%s\t%s\t%s\n' "$path" "$wrote" "$backup" >>"$next"
          continue
        fi
      elif [ "$have" != "$want" ]; then
        if [ "$replace" != 1 ]; then
          fail "$path exists and rayos did not write it; set replaceExisting to replace it"
          continue
        fi
        backup=$S/backup/$(printf '%s' "$path" | sha256sum | cut -d' ' -f1)
        cp -p "$path" "$backup" || {
          fail "$path cannot be kept as a backup, so rayos leaves it"
          continue
        }
      fi
    fi
    if [ "$(sum "$path" 2>/dev/null || echo -)" != "$want" ] ||
      [ "$(stat -c '%a %U %G' "$path")" != "$(printf '%o' "0$mode") $user $group" ]; then
      put "$src" "$path" "$mode" "$user:$group" || {
        fail "writing $path failed"
        # Keep the old record and its backup, so the next run tries again.
        if has "$path" "$S/files.tsv"; then
          printf '%s\t%s\t%s\n' "$path" "$(field "$path" 2 "$S/files.tsv")" "$backup" >>"$next"
        elif [ "$backup" != - ]; then
          printf '%s\t-\t%s\n' "$path" "$backup" >>"$next"
        fi
        continue
      }
    fi
    printf '%s\t%s\t%s\n' "$path" "$want" "$backup" >>"$next"
  done <"$B/files.tsv"
  # Files that left the set: remove them, or bring back the file that was there before.
  while IFS="$tab" read -r path wrote backup; do
    [ -n "$path" ] || continue
    has "$path" "$next" && continue
    has "$path" "$B/files.tsv" && continue
    if [ -e "$path" ] && [ "$(sum "$path")" != "$wrote" ]; then
      echo "ray-box: $path changed since rayos wrote it, so it stays" >&2
      continue
    fi
    if [ "$backup" != - ] && [ -e "$backup" ]; then
      mv -f "$backup" "$path"
    else
      rm -f "$path"
    fi
  done <"$S/files.tsv"
  mv -f "$next" "$S/files.tsv"
}

# services.tsv in the state: name, hash, restart. The files placed for a service are listed
# in state/services/NAME, so a removed service takes them along.
converge_services() {
  put "$B/bin/ray-box-exec" /var/lib/ray-box/bin/ray-box-exec 0755 root:root
  next=$S/services.next
  : >"$next"
  changed=0
  while IFS="$tab" read -r n hash restart; do
    [ -n "$n" ] || continue
    d=$B/services/$n
    old=$(field "$n" 2 "$S/services.tsv")
    if [ "$old" != "$hash" ]; then
      rm -rf "$SVC/$n.new"
      mkdir -p "$SVC/$n.new"
      cp -R "$d/own" "$SVC/$n.new/own"
      chmod -R a+rX "$SVC/$n.new"
      rm -rf "${SVC:?}/$n"
      mv "$SVC/$n.new" "$SVC/$n"
    fi
    # Also with the same hash, so the daily check puts back an edited or deleted unit.
    ok=1
    owns=$S/services/$n.next
    : >"$owns"
    while IFS="$tab" read -r payload dest mode; do
      [ -n "$payload" ] || continue
      mine=0
      grep -qxF "$dest" "$S/services/$n" 2>/dev/null && mine=1
      if [ "$(sum "$dest" 2>/dev/null || echo -)" = "$payload" ]; then
        [ "$mine" = 0 ] || printf '%s\n' "$dest" >>"$owns"
        continue
      fi
      if [ -e "$dest" ] && [ "$mine" = 0 ]; then
        fail "service $n: $dest exists and rayos did not write it"
        ok=0
        continue
      fi
      if put "$d/place/$payload" "$dest" "$mode" root:root; then
        printf '%s\n' "$dest" >>"$owns"
      else
        ok=0
        [ "$mine" = 0 ] || printf '%s\n' "$dest" >>"$owns"
      fi
      changed=1
    done <"$d/place.tsv"
    if [ -e "$S/services/$n" ]; then
      while IFS= read -r dest; do
        cut -f2 "$d/place.tsv" | grep -qxF "$dest" && continue
        if rm -f "$dest"; then
          changed=1
        else
          fail "service $n: removing $dest failed"
          printf '%s\n' "$dest" >>"$owns"
          ok=0
        fi
      done <"$S/services/$n"
    fi
    mv -f "$owns" "$S/services/$n"
    if [ "$ok" = 1 ]; then
      printf '%s\t%s\t%s\n' "$n" "$hash" "$restart" >>"$next"
    elif [ -n "$old" ]; then
      # Keep the old record, so the service is not taken for a removed one.
      printf '%s\t%s\t%s\n' "$n" "$old" "$restart" >>"$next"
    fi
  done <"$B/services.tsv"
  [ "$changed" = 0 ] || init_reload || fail "init reload failed"
  started=$S/services.started
  : >"$started"
  while IFS="$tab" read -r n hash restart; do
    [ -n "$n" ] || continue
    old=$(field "$n" 2 "$S/services.tsv")
    if [ "$old" != "$hash" ]; then
      if ! init_svc_start "$n"; then
        fail "service $n did not start"
        # Keep the old hash, so the next run starts it again.
        hash=${old:--}
      fi
    else
      init_svc_ensure "$n" "$restart" || fail "service $n is not running"
    fi
    printf '%s\t%s\t%s\n' "$n" "$hash" "$restart" >>"$started"
  done <"$next"
  mv -f "$started" "$next"
  # Services that left the set: stop, disable and remove their files.
  removed=0
  while IFS="$tab" read -r n hash restart; do
    [ -n "$n" ] || continue
    has "$n" "$next" && continue
    has "$n" "$B/services.tsv" && continue
    if ! init_svc_remove "$n"; then
      # Keep the record, so the next run stops and removes the service again.
      fail "stopping service $n failed"
      printf '%s\t%s\t%s\n' "$n" "$hash" "$restart" >>"$next"
      continue
    fi
    if [ -e "$S/services/$n" ]; then
      gone=1
      while IFS= read -r dest; do
        rm -f "$dest" || gone=0
      done <"$S/services/$n"
      if [ "$gone" = 0 ]; then
        # Keep the record, so the next run removes the files again.
        fail "removing the files of service $n failed"
        printf '%s\t%s\t%s\n' "$n" "$hash" "$restart" >>"$next"
        continue
      fi
      rm -f "$S/services/$n"
    fi
    rm -rf "${SVC:?}/$n"
    removed=1
  done <"$S/services.tsv"
  [ "$removed" = 0 ] || init_reload || true
  mv -f "$next" "$S/services.tsv"
}

# The feature script runs again only when its text changes, like the old box setup.
converge_features() {
  [ -s "$B/features.sh" ] || return 0
  want=$(sum "$B/features.sh")
  [ "$(cat "$S/features.tsv")" = "$want" ] && return 0
  if bash "$B/features.sh"; then
    printf '%s\n' "$want" >"$S/features.tsv"
  else
    fail "features failed, they run again next time"
  fi
}

# Each tool runs as its user and leaves a marker in the user's home, which survives a rebuild.
converge_tools() {
  while IFS="$tab" read -r n user hash; do
    [ -n "$n" ] || continue
    home=$(getent passwd "$user" | cut -d: -f6)
    [ -n "$home" ] || {
      fail "tool $n: no user $user"
      continue
    }
    state=$home/.local/state/ray-box
    [ "$(cat "$state/$n" 2>/dev/null)" = "$hash" ] && continue
    script=$(mktemp /tmp/ray-box-tool.XXXXXX)
    cp "$B/tools/$n.sh" "$script"
    chmod 0644 "$script"
    if as_user "$user" "bash -euo pipefail $script"; then
      as_user "$user" "mkdir -p '$state' && printf '%s\n' $hash >'$state/$n'" ||
        fail "tool $n: no marker, it runs again next time"
    else
      fail "tool $n failed"
    fi
    rm -f "$script"
  done <"$B/tools.tsv"
}

if [ "$MODE" = full ]; then
  pm_repair || fail "repairing the package manager failed"
  converge_sources
  converge_packages
  converge_groups
  converge_users
fi
converge_files
converge_services
if [ "$MODE" = full ]; then
  converge_features
  converge_tools
fi
exit "$failed"
