#!/bin/sh
# setup_caddy.sh - install Caddy, serve /var/www/kit over HTTPS for kiberkit.duckdns.org.
# POSIX sh (dash). Idempotent: re-running updates config and restarts the service.
set -e

DOMAIN=kiberkit.duckdns.org
ROOT=/var/www/kit

command -v curl >/dev/null 2>&1 || { echo "curl missing"; exit 2; }

if [ ! -x /usr/local/bin/caddy ]; then
    echo "downloading caddy..."
    curl -sSL "https://caddyserver.com/api/download?os=linux&arch=amd64" -o /tmp/caddy.tar.gz
    tar -xzf /tmp/caddy.tar.gz -C /tmp
    install -m 0755 /tmp/caddy /usr/local/bin/caddy
    rm -f /tmp/caddy /tmp/caddy.tar.gz
fi

mkdir -p /etc/caddy "$ROOT"
cat > /etc/caddy/Caddyfile <<EOF
{
    email admin@$DOMAIN
}

$DOMAIN {
    root * $ROOT
    encode gzip
    file_server browse
    header {
        X-Content-Type-Options nosniff
        Strict-Transport-Security "max-age=31536000"
    }
    respond /health 200
}
EOF

cat > /etc/systemd/system/caddy.service <<'EOF'
[Unit]
Description=Caddy web server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/caddy run --config /etc/caddy/Caddyfile --adapter caddyfile
ExecReload=/usr/local/bin/caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

printf 'kiberkit kit mirror\nhealth: /health\n' > "$ROOT/index.html"

systemctl daemon-reload
systemctl enable caddy >/dev/null 2>&1 || true
systemctl restart caddy
sleep 4

echo "--- status:"
systemctl is-active caddy
echo "--- listeners:"
ss -tln | grep -E ':(80|443) ' || echo none
echo "--- local https probe:"
curl -sS -o /dev/null -w 'local=%{http_code}\n' "https://$DOMAIN/health" || true
