#!/bin/sh
# Deploy the Kiberkit control plane on the VPS. POSIX sh.
set -eu

DIR=/opt/kiberkit-control
mkdir -p "$DIR"

install -m 644 "$DIR/kit-control.service" /etc/systemd/system/kit-control.service

PUB=$(docker exec amnezia-wg awg show wg0 2>/dev/null | sed -n 's/^[[:space:]]*public key:[[:space:]]*//p' | head -1)
if [ -z "$PUB" ]; then
    echo "FATAL: server public key not found" >&2
    exit 1
fi

if [ ! -f "$DIR/config.json" ]; then
    python3 - "$PUB" "$DIR" <<'PY'
import json, sys
pub, base = sys.argv[1], sys.argv[2]
cfg = json.load(open(base + "/config.example.json", encoding="utf-8"))
cfg["server_public_key"] = pub
json.dump(cfg, open(base + "/config.json", "w", encoding="utf-8"), indent=2)
PY
    chmod 600 "$DIR/config.json"
fi

if [ ! -f "$DIR/admin.token" ]; then
    python3 -c 'import secrets; print(secrets.token_hex(32))' > "$DIR/admin.token"
    chmod 600 "$DIR/admin.token"
fi

python3 -m py_compile "$DIR/kk_control.py"
systemctl daemon-reload
systemctl enable kit-control.service >/dev/null
systemctl restart kit-control.service
sleep 1
systemctl is-active kit-control.service

TS=$(date +%Y%m%d-%H%M%S)
if [ -f /etc/caddy/Caddyfile ] && ! grep -q '/api/v2/request' /etc/caddy/Caddyfile; then
    cp -a /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.bak-v2-$TS"
    if ! python3 "$DIR/patch_caddy.py" /etc/caddy/Caddyfile; then
        cp -a "/etc/caddy/Caddyfile.bak-v2-$TS" /etc/caddy/Caddyfile
        echo "FATAL: Caddy patch failed" >&2
        exit 1
    fi
    if ! caddy validate --config /etc/caddy/Caddyfile >/tmp/caddy-validate.log 2>&1; then
        cp -a "/etc/caddy/Caddyfile.bak-v2-$TS" /etc/caddy/Caddyfile
        echo "FATAL: Caddy validation failed" >&2
        cat /tmp/caddy-validate.log >&2
        exit 1
    fi
    systemctl reload caddy
    echo "caddy=patched"
else
    echo "caddy=already"
fi

echo "control=deployed"
