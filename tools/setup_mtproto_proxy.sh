#!/bin/sh
# setup_mtproto_proxy.sh - install and run mtprotoproxy on the VPS.
# POSIX sh (dash). Prints the secret at the end.
set -e

PORT=2443
DIR=/opt/mtproto
USER_NAME=paul

command -v python3 >/dev/null 2>&1 || { echo "python3 missing"; exit 2; }

if [ ! -f "$DIR/mtprotoproxy.py" ]; then
    mkdir -p "$DIR"
    tmp=/tmp/mtproto.tar.gz
    curl -sSL -o "$tmp" https://github.com/alexbers/mtprotoproxy/archive/refs/heads/master.tar.gz
    tar -xzf "$tmp" -C "$DIR" --strip-components=1
    rm -f "$tmp"
fi

SECRET=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')

cat > "$DIR/config.py" <<EOF
PORT = $PORT
USERS = {"$USER_NAME": "$SECRET"}
MODTAG = "7a1f2c9a1b3e4d5f8a9b0c1d2e3f4a5b"
TLS_DOMAIN = "www.microsoft.com"
EOF

cat > /etc/systemd/system/mtprotoproxy.service <<EOF
[Unit]
Description=MTProto proxy for Telegram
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
systemctl enable mtprotoproxy >/dev/null 2>&1 || true
systemctl restart mtprotoproxy
sleep 2

echo "PORT=$PORT"
echo "SECRET=$SECRET"
echo "TG_PASTE=server 46.226.165.226, port $PORT, secret $SECRET"
ss -tlnp | grep ":$PORT " || echo "WARN: port $PORT is not listening"
systemctl is-active mtprotoproxy
