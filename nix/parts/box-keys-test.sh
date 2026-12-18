# Unit test of the source key records in _guest/keys.sh: shared keys, changed keys, keys
# that were there before rayos and failed deletes. Usage: sh box-keys-test.sh <keys.sh>
# shellcheck shell=sh disable=SC1090
set -eu
t=$(mktemp -d)
S=$t/state
k=$t/keys
mkdir -p "$S" "$k"
sum() { sha256sum "$1" | cut -d' ' -f1; }
write_source() { cat >"$1"; }
deny=
pm_key_delete() {
  [ "$1" != "$deny" ] || return 1
  rm -f "$k/$1"
}
. "$1"
# An adapter records the use only after it wrote the source.
add() { key_file "$@" && key_use "$1" "$2"; }
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
echo one >"$t/one"
echo two >"$t/two"

# A key that was there before rayos is used, never owned and never deleted.
cp "$t/one" "$k/distro"
add a distro "$k/distro" "$t/one" || fail "a matching distro key was refused"
[ ! -e "$S/keys/distro.owned" ] || fail "rayos owns the distro key"
key_drop a
key_sweep
[ -e "$k/distro" ] || fail "the sweep deleted the distro key"
# A different key under the name of a key that rayos did not add is refused.
if add b distro "$k/distro" "$t/two"; then fail "a different key replaced the distro key"; fi
[ "$(cat "$k/distro")" = one ] || fail "the distro key changed"

# A key that two sources share goes only after the last of them.
add c shared "$k/shared" "$t/one"
add d shared "$k/shared" "$t/one"
# A second source may not replace the content of a key that another source uses.
if add d shared "$k/shared" "$t/two"; then fail "d replaced the key that c uses"; fi
key_drop c
key_sweep
[ -e "$k/shared" ] || fail "the shared key was deleted while d uses it"
key_drop d
key_sweep
[ ! -e "$k/shared" ] || fail "the shared key stayed after its last source"
[ ! -e "$S/keys/shared.owned" ] || fail "the mark of the deleted key stayed"

# A source that changes its key loses the old one at the sweep.
add e old "$k/old" "$t/one"
add e new "$k/new" "$t/two"
key_sweep
[ ! -e "$k/old" ] || fail "the old key of e stayed"
[ ! -e "$S/keys/old.owned" ] || fail "the mark of the old key of e stayed"
[ -e "$k/new" ] || fail "the sweep deleted the key that e uses"
# A change to a key that was there before rayos deletes the old one and does not own the new one.
cp "$t/one" "$k/distro2"
add e distro2 "$k/distro2" "$t/one"
key_sweep
[ ! -e "$k/new" ] || fail "the key that e used before stayed"
key_drop e
key_sweep
[ -e "$k/distro2" ] || fail "the sweep deleted a key that was there before rayos"

# A failed add of a new key keeps the old key in use.
add g kept "$k/kept" "$t/one" || fail "the first key of g was refused"
key_file g fresh "$k/fresh" "$t/two" || fail "the new key of g was refused"
key_sweep
[ -e "$k/kept" ] || fail "a failed add lost the old key"
[ ! -e "$k/fresh" ] || fail "the key of a failed add stayed"
key_drop g
key_sweep

# A failed delete keeps the mark, so the next sweep tries again.
add f flaky "$k/flaky" "$t/one"
add z zeta "$k/zeta" "$t/one"
key_drop f
key_drop z
deny=flaky
if key_sweep; then fail "a failed delete was not reported"; fi
[ ! -e "$k/zeta" ] || fail "the sweep stopped at the failed delete"
[ -e "$S/keys/flaky.owned" ] || fail "a failed delete lost its mark"
[ -e "$k/flaky" ] || fail "the test delete did not fail"
deny=
key_sweep
[ ! -e "$k/flaky" ] || fail "the next sweep did not delete the key"

rm -rf "$t"
echo "PASS keys"
