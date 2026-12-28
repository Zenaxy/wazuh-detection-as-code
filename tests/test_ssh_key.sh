#!/usr/bin/env bash
set -euo pipefail

ALERTS=/var/ossec/logs/alerts/alerts.json
KEYS="$HOME/.ssh/authorized_keys"

count() {
  sudo grep -c "\"id\":\"$1\"" "$ALERTS" || true
}

expect_alert() {
  for _ in $(seq 60); do
    if [ "$(count "$1")" -gt "$2" ]; then
      echo "PASS: $3 (rule $1)"
      return
    fi
    sleep 1
  done
  echo "FAIL: $3 (rule $1 did not fire)"
  exit 1
}

ssh-keygen -q -t ed25519 -N "" -C attacker -f /tmp/attacker
rm -f "$KEYS"
sleep 10

before=$(count 100202)
cat /tmp/attacker.pub >> "$KEYS"
expect_alert 100202 "$before" "attacker creates authorized_keys"
sleep 10

before=$(count 100201)
cat /tmp/attacker.pub >> "$KEYS"
expect_alert 100201 "$before" "attacker adds a key"
sleep 10

before=$(count 100200)
high_before=$(count 100201)
sed -i '/ attacker$/d' "$KEYS"
expect_alert 100200 "$before" "admin removes the key"
sleep 10

if [ "$(count 100201)" -ne "$high_before" ]; then
  echo "FAIL: removing a key raised a high alert"
  exit 1
fi
echo "PASS: removing a key stays low"
