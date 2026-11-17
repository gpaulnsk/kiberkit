#!/bin/sh
# setup_mtproto_multi.sh - additional MTProto proxy instances (same secret).
# Keeps the existing 2443 service untouched; adds one service per port.
# POSIX sh (dash on the VPS).
set -e

SECRET=48f0abae439b0015c2ac1ba1abdf1fc2
PORTS="2053 10443"

for P in $PORTS; do
    DIR=/opt/mtproto-$P
    if [ ! -d "$DIR" ]; then
        cp -r /opt/mtproto "$DIR"
        rm -f "$DIR/proxy.log" "$DIR/proxy.log.1"
    fi
    cat > "$DIR/config.py" <<EOF
PORT = $P
USERS = {"paul": "$SECRET"}
PREFER_IPV6 = False
USE_MIDDLE_PROXY = True
VERBOSE = False
TLS_DOMAIN = "www.microsoft.com"
EOF

    cat > /etc/systemd/system/mtprotoproxy-$P.service <<EOF
[Unit]
Description=MTProto proxy on port $P
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$DIR
ExecStart=/usr/bin/python3 $DIR/mtprotoproxy.py
Restart=always
RestartSec=3
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable mtprotoproxy-$P >/dev/null 2>&1 || true
    systemctl restart mtprotoproxy-$P
done

sleep 3
echo "--- active services:"
systemctl is-active mtprotoproxy mtprotoproxy-2053 mtprotoproxy-10443
echo "--- listeners:"
ss -tln | grep -E ':(2443|2053|10443) '
