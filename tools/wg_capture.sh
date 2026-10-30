#!/bin/sh
echo "=== slot11 transfer now ==="
docker exec amnezia-wg awg show wg0 transfer | grep GigDM1al
echo "=== tcpdump check ==="
if command -v tcpdump >/dev/null 2>&1; then
  echo HAVE_TCPDUMP
else
  echo NO_TCPDUMP - installing
  apt-get -qq update >/dev/null 2>&1
  DEBIAN_FRONTEND=noninteractive apt-get -qq -y install tcpdump >/dev/null 2>&1
  command -v tcpdump >/dev/null 2>&1 && echo INSTALLED || { echo INSTALL_FAILED; exit 1; }
fi
echo "=== capture 25s udp/51821 with 109.174.48.53 ==="
timeout 25 tcpdump -i any -nn -s0 -Q inout 'udp port 51821 and host 109.174.48.53' 2>&1 | tail -80
echo "=== slot11 transfer after ==="
docker exec amnezia-wg awg show wg0 transfer | grep GigDM1al
echo "=== done ==="
