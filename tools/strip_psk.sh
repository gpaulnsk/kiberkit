#!/bin/sh
# strip_psk.sh - remove preshared keys from ALL peers of wg0.
# Reason: the mihomo core in KiberportalX app 2.0.1 cannot validate
# PSK-encrypted WireGuard handshake RESPONSES (client silently drops them).
# Peers WITHOUT psk handshake fine (verified: slot1 host + slot12 test).
# Live-apply: peers are removed and re-added with the same keys, no restart.
set -e

CONF=/opt/amnezia/wg0.conf
CT=amnezia-wg

echo "== peers with PresharedKey in $CONF =="
PAIRS=$(awk '
function flush() { if (psk && pub != "") print pub " " ip }
/^\[Peer\]/ { flush(); pub=""; psk=0; ip="" }
/^PublicKey = / { pub=$3 }
/^PresharedKey = / { psk=1 }
/^AllowedIPs = / { ip=$3 }
END { flush() }
' "$CONF")
if [ -z "$PAIRS" ]; then echo "(none - already clean)"; exit 0; fi
echo "$PAIRS"

echo "== removing PresharedKey lines from conf =="
sed -i '/^PresharedKey = /d' "$CONF"
if grep -q "^PresharedKey = " "$CONF"; then echo "ERROR: psk lines still present"; exit 1; fi
echo "conf cleaned"

echo "== re-adding peers LIVE without psk =="
echo "$PAIRS" | while read PUB IP; do
  [ -z "$PUB" ] && continue
  docker exec $CT awg set wg0 peer "$PUB" remove
  docker exec $CT awg set wg0 peer "$PUB" allowed-ips "$IP"
  echo "  $IP  peer ${PUB:0:12}... re-added (no psk)"
done

echo "== verify: awg show wg0 dump (psk column must be 0/base64-none) =="
docker exec $CT awg show wg0 dump | awk 'NR>1 {print substr($1,1,12), "psk="$4}'
echo "== done =="
