#!/bin/sh
# mtproto_check.sh - status of the MTProto proxy on the VPS.
systemctl is-active mtprotoproxy
echo "conns=$(ss -tn | grep -c ':2443')"
echo "dc_out=$(ss -tnp | grep python3 | grep -c ':443')"
echo "config:"
cat /opt/mtproto/config.py
echo "log:"
journalctl -u mtprotoproxy --no-pager -n 10 | tail -6
