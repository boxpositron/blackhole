#!/bin/sh
# Add every list in blocklists.txt that Pi-hole does not have yet, then rebuild
# gravity if anything was added. Runs in the Pi-hole image (curl and jq).
set -eu

API="${PIHOLE_API:-http://pihole/api}"
LISTS="${BLOCKLISTS_FILE:-/blackhole/blocklists.txt}"
: "${PIHOLE_PASSWORD:?set PIHOLE_PASSWORD}"

tries=0
until curl -s -o /dev/null "$API/auth"; do
  tries=$((tries + 1))
  if [ "$tries" -ge 150 ]; then
    echo "Pi-hole API not reachable at $API" >&2
    exit 1
  fi
  sleep 2
done

SID=$(jq -n --arg pw "$PIHOLE_PASSWORD" '{password: $pw}' |
  curl -fsS -X POST "$API/auth" -H 'Content-Type: application/json' -d @- |
  jq -r '.session.sid')
trap 'curl -s -o /dev/null -X DELETE -H "X-FTL-SID: $SID" "$API/auth"' EXIT

current=$(curl -fsS -H "X-FTL-SID: $SID" "$API/lists?type=block" | jq -r '.lists[].address')

added=0
for url in $(grep -Ev '^[[:space:]]*(#|$)' "$LISTS"); do
  if printf '%s\n' "$current" | grep -Fqx "$url"; then
    continue
  fi
  jq -n --arg address "$url" \
    '{address: $address, comment: "blocklists.txt", groups: [0], enabled: true}' |
    curl -fsS -o /dev/null -X POST "$API/lists?type=block" \
      -H "X-FTL-SID: $SID" -H 'Content-Type: application/json' -d @-
  echo "added $url"
  added=$((added + 1))
done

if [ "$added" -gt 0 ]; then
  echo "rebuilding gravity"
  curl -fsS -o /dev/null --max-time 900 -X POST -H "X-FTL-SID: $SID" "$API/action/gravity"
fi
echo "blocklists in sync ($added added)"
