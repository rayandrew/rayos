# Users and groups for converge.sh. Every kind has the shadow tools (useradd and the rest),
# because the bundle adds the shadow package where the base image lacks it.
# shellcheck shell=sh

# u_group_add NAME GID SYSTEM
u_group_add() {
  set -- "$1" "$2" "$3"
  if [ "$2" != - ]; then
    if [ "$3" = 1 ]; then groupadd -r -g "$2" "$1"; else groupadd -g "$2" "$1"; fi
  elif [ "$3" = 1 ]; then
    groupadd -r "$1"
  else
    groupadd "$1"
  fi
}

# u_user_add NAME UID GROUP EXTRA HOME SHELL SYSTEM
u_user_add() {
  n=$1 uid=$2 grp=$3 extra=$4 home=$5 shell=$6 sys=$7
  set -- -s "$shell"
  [ "$uid" = - ] || set -- "$@" -u "$uid"
  if [ "$grp" = - ]; then set -- "$@" -U; else set -- "$@" -g "$grp"; fi
  [ "$extra" = - ] || set -- "$@" -G "$extra"
  [ "$home" = - ] || set -- "$@" -d "$home"
  if [ "$sys" = 1 ]; then set -- "$@" -r; else set -- "$@" -m; fi
  useradd "$@" "$n"
}

# u_user_update NAME EXTRA SHELL: rayos sets the shell and adds groups. It never takes a group away.
u_user_update() {
  set -- "$1" "$2" "$3"
  usermod -s "$3" "$1" || return 1
  [ "$2" = - ] || usermod -a -G "$2" "$1"
}

# An expired account takes no login, also with an SSH key, and keeps its files.
u_lock() {
  usermod -e 1 "$1"
}
u_unlock() {
  usermod -e '' "$1"
}

# u_sudo NAME 0|1
u_sudo() {
  f=/etc/sudoers.d/ray-$1
  if [ "$2" != 1 ]; then
    rm -f "$f"
    return 0
  fi
  if ! grep -Eq '^[@#]includedir /etc/sudoers.d' /etc/sudoers; then
    echo '@includedir /etc/sudoers.d' >>/etc/sudoers
  fi
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$1" >"$f.tmp"
  chmod 0440 "$f.tmp"
  if visudo -cf "$f.tmp" >/dev/null; then
    mv -f "$f.tmp" "$f"
  else
    rm -f "$f.tmp"
    return 1
  fi
}

# as_user NAME COMMAND: a login shell, so the command sees the user's HOME and PATH.
as_user() {
  su -l -s /bin/sh "$1" -c "$2"
}
