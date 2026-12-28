#!/usr/bin/env bash
# Runs on a disposable CI machine only: it overwrites authorized_keys.
set -euo pipefail

KEYS="$HOME/.ssh/authorized_keys"
TMP=$(mktemp -d)

for name in admin attacker1 attacker2; do
  ssh-keygen -q -t ed25519 -N "" -C "$name" -f "$TMP/$name"
done
key() { awk '{print $2}' "$TMP/$1.pub"; }
remove() {
  printf '{"parameters":{"extra_args":["%s","%s","%s"]}}\n' "$1" "$(key attacker1)" "$(key attacker2)" |
    sudo python3 response/remove-ssh-key
}

cat "$TMP"/{attacker1,admin,attacker2}.pub > "$KEYS"
remove "$KEYS"
cmp "$KEYS" "$TMP/admin.pub"
echo "PASS: both attacker keys removed, admin key kept"

cp "$TMP/attacker1.pub" "$TMP/other_file"
if remove "$TMP/other_file"; then
  echo "FAIL: script accepted a file that is not authorized_keys"
  exit 1
fi
cmp "$TMP/other_file" "$TMP/attacker1.pub"
echo "PASS: other files are rejected"

ln -sf /root/protected "$KEYS"
sudo cp "$TMP/attacker1.pub" /root/protected
if remove "$KEYS"; then
  echo "FAIL: script followed a symlink into /root"
  exit 1
fi
sudo cmp /root/protected "$TMP/attacker1.pub"
echo "PASS: a symlink cannot reach root-only files"
