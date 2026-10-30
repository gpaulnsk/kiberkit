#!/bin/sh
echo "=== handshakes + transfer BEFORE ==="
docker exec amnezia-wg awg show wg0 latest-handshakes | grep -v '	0$'
docker exec amnezia-wg awg show wg0 transfer
echo "=== capture 90s all udp/51821 ==="
timeout 90 tcpdump -i any -nn -s0 -Q inout 'udp port 51821' 2>/dev/null | tail -260
echo "=== handshakes + transfer AFTER ==="
docker exec amnezia-wg awg show wg0 latest-handshakes | grep -v '	0$'
docker exec amnezia-wg awg show wg0 transfer
echo "=== done ==="
