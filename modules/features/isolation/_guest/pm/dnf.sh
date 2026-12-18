# dnf adapter for converge.sh: Fedora, with dnf5 or dnf4.
# shellcheck shell=sh disable=SC2154 # tab, S and the s_* names come from converge.sh

pm_repair() {
  :
}

pm_refresh() {
  dnf -y makecache
}

pm_installed() {
  rpm -q "$1" >/dev/null 2>&1
}

pm_install() {
  n=$#
  for s; do
    case $s in *"$tab"*) s="${s%%"$tab"*}-${s#*"$tab"}" ;; esac
    set -- "$@" "$s"
  done
  shift "$n"
  dnf -y install "$@"
}

# dnf5 calls a wanted package "user", dnf4 calls it "install".
pm_mark_explicit() {
  [ "$#" -eq 0 ] && return 0
  dnf -y mark user "$@" >/dev/null 2>&1 || dnf -y mark install "$@" >/dev/null
}

# rpm, not dnf, so a package that others need is refused instead of taking them along,
# and its dependencies stay.
pm_remove() {
  rpm -e "$@"
}

# Both use the version lock. A pin locks one version, a hold locks the one that is there.
pm_pin() {
  dnf -y versionlock delete "$1" >/dev/null 2>&1 || true
  dnf -y versionlock add "$1-$2" >/dev/null
}
pm_unpin() {
  dnf -y versionlock delete "$1" >/dev/null 2>&1 || true
}
pm_hold() {
  dnf -y versionlock add "$1" >/dev/null
}
pm_unhold() {
  pm_unpin "$1"
}

pm_source_add() {
  read_meta "$2" || return 1
  key=/etc/pki/rpm-gpg/ray-$1
  write_source "$key" <"$2/key" || return 1
  printf '[ray-%s]\nname=ray-%s\nbaseurl=%s\nenabled=1\ngpgcheck=1\ngpgkey=file://%s\n' "$1" "$1" "$s_uri" "$key" |
    write_source "/etc/yum.repos.d/ray-$1.repo"
}

pm_source_remove() {
  rm -f "/etc/yum.repos.d/ray-$1.repo" "/etc/pki/rpm-gpg/ray-$1"
}
