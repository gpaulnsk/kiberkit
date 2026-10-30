#!/bin/sh
# strip_psk_live.sh - finish stripping PSK from live peers of wg0.
# Peers that still have a psk in `awg show dump` are removed and re-added
# with the same keys/allowed-ips, WITHOUT preshared key. POSIX sh only.
set -e

CT=amnezia-wg

docker exec $CT awg show wg0 dump | tail -n +2 | while read PUB PSK EP IPS HS RX TX KA; do
  [ -z "$PUB" ] && continue
  if [ "$PSK" != "(none)" ]; then
    docker exec $CT awg set wg0 peer "$PUB" remove
    docker exec $CT awg set wg0 peer "$PUB" allowed-ips "$IPS"
    echo "  $IPS  re-added WITHOUT psk"
  else
    echo "  $IPS  already clean"
  fi
done

echo "== verify =="
sh /opt/show_wg_dump.sh
