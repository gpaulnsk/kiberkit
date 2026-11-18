#!/bin/sh
# deploy_delivery.sh - install private profile delivery (stage 3.3).
#
# Expects on the VPS:
#   /tmp/Caddyfile.new     new Caddyfile
#   /tmp/report_api.new    kit-api with /api/auth and /api/claim
#   /tmp/get.new           one-time code page
#
# POSIX sh (dash). Validates Caddy config and restores it on failure.
set -e

S=$(date +%Y%m%d-%H%M%S)

for f in /tmp/Caddyfile.new /tmp/report_api.new /tmp/get.new; do
    [ -f "$f" ] || { echo "missing $f"; exit 2; }
done

mkdir -p /var/www/kit-private
chown caddy:caddy /var/www/kit-private
chmod 750 /var/www/kit-private

cp -p /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.bak-$S"
cp /tmp/Caddyfile.new /etc/caddy/Caddyfile
if caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/tmp/caddy-val.log 2>&1; then
    systemctl reload caddy
    echo "caddy: reloaded"
else
    cp "/etc/caddy/Caddyfile.bak-$S" /etc/caddy/Caddyfile
    echo "caddy: VALIDATE FAILED, restored"
    tail -3 /tmp/caddy-val.log
    exit 1
fi

if [ -f /opt/report_api.py ]; then
    cp -p /opt/report_api.py "/opt/report_api.py.bak-$S"
fi
cp /tmp/report_api.new /opt/report_api.py
chmod 644 /opt/report_api.py
systemctl restart kit-api
sleep 2
echo -n "kit-api: "
systemctl is-active kit-api
echo -n "health: "
curl -sS http://127.0.0.1:8099/health
echo

install -m 644 /tmp/get.new /var/www/kit/get.html
echo "get.html: installed"

rm -f /tmp/Caddyfile.new /tmp/report_api.new /tmp/get.new
echo "done: $S"
