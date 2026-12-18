# Unit test of the source key records in _guest/keys.sh: shared keys, changed keys and keys
# that were there before rayos. Usage: sh box-keys-test.sh <keys.sh>
# shellcheck shell=sh disable=SC1090
set -eu
t=$(mktemp -d)
S=$t/state
k=$t/keys
mkdir -p "$S" "$k"
sum() { sha256sum "$1" | cut -d' ' -f1; }
write_source() { cat >"$1"; }
. "$1"
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
echo one >"$t/one"
echo two >"$t/two"

# A key that was there before rayos is used, never owned and never freed.
cp "$t/one" "$k/distro"
key_file a distro "$k/distro" "$t/one" || fail "a matching distro key was refused"
[ ! -e "$S/keys/distro.owned" ] || fail "rayos owns the distro key"
key_drop a
[ -z "$KEY_FREED" ] || fail "dropping a source freed the distro key"
# A different key under the name of a key that rayos did not add is refused.
if key_file b distro "$k/distro" "$t/two"; then fail "a different key replaced the distro key"; fi
[ "$(cat "$k/distro")" = one ] || fail "the distro key changed"

# A key that two sources share goes only with the last of them.
key_file c shared "$k/shared" "$t/one"
key_file d shared "$k/shared" "$t/one"
key_drop c
[ -z "$KEY_FREED" ] || fail "the shared key was freed while d uses it"
key_drop d
[ "$KEY_FREED" = shared ] || fail "the shared key was not freed with its last source"

# A source that changes its key frees the old one.
key_file e old "$k/old" "$t/one"
key_file e new "$k/new" "$t/two"
[ "$KEY_FREED" = old ] || fail "the old key of e was not freed"
# A change to a key that was there before rayos frees the old one and does not own the new one.
cp "$t/one" "$k/distro2"
key_file e distro2 "$k/distro2" "$t/one"
[ "$KEY_FREED" = new ] || fail "the key that e used before was not freed"
key_drop e
[ -z "$KEY_FREED" ] || fail "dropping e freed a key that was there before rayos"

rm -rf "$t"
echo "PASS keys"
