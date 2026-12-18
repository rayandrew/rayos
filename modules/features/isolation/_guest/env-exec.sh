#!/bin/sh
# Starts one box service the same way on every init: sets the working folder and the
# environment, then execs the command. The init has already switched to the service user.
# Usage: ray-box-exec <service folder>, which holds own/argv, own/env, own/envfile, own/cwd.
set -eu
dir=$1/own

# Reads KEY=VALUE lines as they are: no quotes, no $ expansion, no shell.
load_env() {
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      '' | '#'*) continue ;;
    esac
    case $line in
      *=*) ;;
      *)
        echo "ray-box-exec: bad line in $2, it has no =" >&2
        exit 1
        ;;
    esac
    key=${line%%=*}
    case $key in
      '' | [0-9]* | *[!A-Za-z0-9_]*)
        echo "ray-box-exec: bad line in $2: $key" >&2
        exit 1
        ;;
    esac
    export "$key=${line#*=}"
  done <"$1"
}

# Always, because some inits keep root's HOME after they switch the user.
HOME=$(getent passwd "$(id -un)" | cut -d: -f6)
export HOME
[ -s "$dir/env" ] && load_env "$dir/env" "the service environment"
if [ -s "$dir/envfile" ]; then
  IFS= read -r envfile <"$dir/envfile"
  load_env "$envfile" "$envfile"
fi
if [ -s "$dir/cwd" ]; then
  IFS= read -r cwd <"$dir/cwd"
  cd "$cwd"
fi

# argv holds one argument per line.
set --
while IFS= read -r arg || [ -n "$arg" ]; do
  set -- "$@" "$arg"
done <"$dir/argv"
exec "$@"
