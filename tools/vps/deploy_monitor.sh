#!/bin/sh
# deploy_monitor.sh - install kit-wg-monitor (5-minute WireGuard activity snapshot).
#
# Expects /tmp/wg_monitor.py on the VPS. Installs:
#   /opt/wg_monitor.py
#   /etc/systemd/system/kit-wg-monitor.service
#   /etc/systemd/system/kit-wg-monitor.timer
# Then runs one snapshot and prints the summary.
set -e

[ -f /tmp/wg_monitor.py ] || { echo "missing /tmp/wg_monitor.py"; exit 2; }

install -m 755 /tmp/wg_monitor.py /opt/wg_monitor.py

cat > /etc/systemd/system/kit-wg-monitor.service <<'EOF'
[Unit]
Description=Kiberkit WireGuard activity snapshot

[Service]
Type=oneshot
ExecStart=/usr/bin/python3 /opt/wg_monitor.py
Nice=10
EOF

cat > /etc/systemd/system/kit-wg-monitor.timer <<'EOF'
[Unit]
Description=Run kiberkit WG monitor every 5 minutes

[Timer]
OnBootSec=30
OnUnitActiveSec=300
AccuracySec=30

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now kit-wg-monitor.timer
systemctl start kit-wg-monitor.service
sleep 1
echo -n "timer: "
systemctl is-active kit-wg-monitor.timer
ls -l /opt/kit-wg-state.json
python3 - <<'PY'
import json
d = json.load(open('/opt/kit-wg-state.json'))
p = d.get('peers') or {}
print('peers', len(p), 'with handshake', sum(1 for x in p.values() if x.get('last_handshake')))
PY

rm -f /tmp/wg_monitor.py
echo "done"
