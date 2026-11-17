#!/bin/sh
# vps_capacity.sh - link speed, load and per-user proxy stats.
echo "== link speed"
for i in eth0 ens3 enp1s0 ens18; do
    if [ -r "/sys/class/net/$i/speed" ]; then
        printf '%s = %s Mb/s\n' "$i" "$(cat /sys/class/net/$i/speed)"
    fi
done
echo "== cpu"
nproc
uptime
echo "== proxy stats per user (last lines)"
for s in mtprotoproxy mtprotoproxy-2053 mtprotoproxy-10443; do
    echo "-- $s"
    journalctl -u "$s" --no-pager -n 400 2>/dev/null | grep ' MB, ' | tail -3
done
echo "== established per port"
for p in 2443 2053 10443; do
    printf '%s: %s conns\n' "$p" "$(ss -tn state established | grep -c ":$p ")"
done
