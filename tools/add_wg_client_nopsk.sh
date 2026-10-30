#!/bin/sh
# add_wg_client_nopsk.sh - TEST: add a peer WITHOUT preshared key
# (PSK-bug hypothesis: custom mihomo core drops PSK-encrypted handshake responses)
# Usage: sh add_wg_client_nopsk.sh <client-number>
set -e

NUM="$1"
if [ -z "$NUM" ]; then echo "usage: $0 <num>"; exit 1; fi
if [ "$NUM" = "2" ]; then echo "ERROR: 10.8.2.2 is the SERVER address"; exit 1; fi

CONF=/opt/amnezia/wg0.conf
IP="10.8.2.$NUM"
CT=amnezia-wg

echo "== generating keys for client $NUM (NO PSK) =="
CPRIV=$(docker exec $CT awg genkey)
CPUB=$(echo "$CPRIV" | docker exec -i $CT awg pubkey)
echo "client pub: $CPUB"

echo "== checking conflicts =="
if grep -q "$CPUB" "$CONF"; then echo "peer already exists"; exit 1; fi
if grep -q "AllowedIPs = $IP/32" "$CONF"; then echo "IP $IP already assigned"; exit 1; fi

cat >> "$CONF" <<EOF

# client$NUM-nopsk added $(date -u +%Y-%m-%dT%H:%M:%SZ)
[Peer]
PublicKey = $CPUB
AllowedIPs = $IP/32
EOF

echo "== applying LIVE =="
docker exec $CT awg set wg0 peer "$CPUB" allowed-ips "$IP/32"
docker exec $CT awg show wg0 | grep -A2 "$CPUB" || echo "(peer will appear after first handshake)"

echo "== PRIVATE KEY (for client $NUM): $CPRIV =="
echo "== PUBLIC KEY: $CPUB =="
echo "== done: peer persisted in $CONF, live on interface, NO PSK =="
