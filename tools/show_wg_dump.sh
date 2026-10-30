#!/bin/sh
# show_wg_dump.sh - compact live state of wg0 peers (psk column visible)
echo "== live peers (pub / psk / allowed-ips / handshake) =="
docker exec amnezia-wg awg show wg0 dump | tail -n +2 | while read PUB PSK EP IPS HS RX TX REST; do
  echo "${PUB}  psk=${PSK}  ips=${IPS}  hs=${HS}"
done
