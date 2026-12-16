#!/bin/sh
# Deploy or update Kiberkit Server control plane on a VPS. POSIX sh.
# Usage: deploy_vps.sh [install|update|auto]
# Env: KK_DIR (default /opt/kiberkit-control), KK_PUBLIC_URL, KK_SERVER_PUBLIC_KEY
set -eu

MODE=${1:-auto}
DIR=${KK_DIR:-/opt/kiberkit-control}
SRC=$(cd "$(dirname "$0")" && pwd)
TS=$(date +%Y%m%d-%H%M%S)

if [ "$MODE" = "auto" ]; then
  if [ -f "$DIR/config.json" ]; then MODE=update; else MODE=install; fi
fi
if [ "$MODE" != "install" ] && [ "$MODE" != "update" ]; then
  echo "usage: deploy_vps.sh [install|update|auto]" >&2
  exit 2
fi

if ! command -v python3 >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update && apt-get install -y python3
  else
    echo "FATAL: python3 not found" >&2
    exit 1
  fi
fi

# Optional dependency installation on a fresh Debian/Ubuntu VPS.
if ! command -v docker >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
  apt-get update >/dev/null 2>&1 || true
  apt-get install -y docker.io >/dev/null 2>&1 || true
  systemctl enable --now docker >/dev/null 2>&1 || true
fi
if ! command -v caddy >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
  apt-get update >/dev/null 2>&1 || true
  apt-get install -y caddy >/dev/null 2>&1 || true
fi

mkdir -p "$DIR"
BK=""
if [ "$MODE" = "update" ]; then
  BK="$DIR/backups/deploy-$TS"
  mkdir -p "$BK"
  for f in kk_control.py kkctl.py VERSION README.md profile.full.template.yaml profile.template.yaml deploy_vps.sh merge_template.py patch_caddy.py kit-control.service config.example.json; do
    if [ -f "$DIR/$f" ]; then cp -a "$DIR/$f" "$BK/$f"; fi
  done
fi

rollback() {
  if [ -n "$BK" ] && [ -d "$BK" ]; then
    cp -a "$BK"/. "$DIR"/ 2>/dev/null || true
    systemctl restart kit-control.service >/dev/null 2>&1 || true
    echo "rolled_back=yes"
  fi
}

for f in kk_control.py kkctl.py VERSION README.md profile.template.yaml profile.full.template.yaml deploy_vps.sh merge_template.py patch_caddy.py dump_profile.py config.example.json; do
  if [ -f "$SRC/$f" ]; then cp -f "$SRC/$f" "$DIR/$f"; fi
done
chmod +x "$DIR/deploy_vps.sh" 2>/dev/null || true

if [ -f "$SRC/kit-control.service" ]; then
  sed "s#/opt/kiberkit-control#$DIR#g" "$SRC/kit-control.service" > /etc/systemd/system/kit-control.service
  systemctl daemon-reload
fi

# Profile template: install on first deploy; merge custom explicit rules on update.
if [ -f "$SRC/profile.full.template.yaml" ]; then
  if [ ! -f "$DIR/profile.full.template.yaml" ]; then
    cp -f "$SRC/profile.full.template.yaml" "$DIR/profile.full.template.yaml"
    echo "template=installed"
  else
    cp -f "$SRC/profile.full.template.yaml" "$DIR/profile.full.template.yaml.new"
    if python3 "$DIR/merge_template.py" "$DIR/profile.full.template.yaml" "$DIR/profile.full.template.yaml.new" "$DIR/profile.full.template.yaml.merged" >/tmp/kk-merge.log 2>&1; then
      mv -f "$DIR/profile.full.template.yaml.merged" "$DIR/profile.full.template.yaml"
      rm -f "$DIR/profile.full.template.yaml.new"
      echo "template=merged $(cat /tmp/kk-merge.log)"
    else
      rm -f "$DIR/profile.full.template.yaml.new" "$DIR/profile.full.template.yaml.merged"
      echo "template=preserved"
    fi
  fi
fi

if [ ! -f "$DIR/config.json" ]; then
  PUB=${KK_SERVER_PUBLIC_KEY:-}
  if [ -z "$PUB" ] && command -v docker >/dev/null 2>&1; then
    PUB=$(docker exec amnezia-wg awg show wg0 2>/dev/null | sed -n 's/^[[:space:]]*public key:[[:space:]]*//p' | head -1)
  fi
  if [ -z "$PUB" ]; then
    echo "FATAL: server public key not found (install amnezia-wg container or set KK_SERVER_PUBLIC_KEY)" >&2
    exit 1
  fi
  python3 - "$PUB" "$DIR" "${KK_PUBLIC_URL:-}" "${KK_ENDPOINT_HOST:-}" <<'PY'
import json, os, sys
pub, base, public_url, endpoint_host = sys.argv[1], sys.argv[2], sys.argv[3].rstrip("/"), sys.argv[4]
cfg = json.load(open(os.path.join(base, "config.example.json"), encoding="utf-8"))
cfg["server_public_key"] = pub
cfg["db"] = os.path.join(base, "control.db")
cfg["admin_token_file"] = os.path.join(base, "admin.token")
cfg["profile_template"] = os.path.join(base, "profile.full.template.yaml")
if public_url:
    cfg["public_url"] = public_url
if endpoint_host:
    cfg["endpoint_host"] = endpoint_host
elif public_url:
    from urllib.parse import urlparse
    cfg["endpoint_host"] = urlparse(public_url).hostname or ""
tmp = os.path.join(base, "config.json.tmp")
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
os.replace(tmp, os.path.join(base, "config.json"))
PY
  chmod 600 "$DIR/config.json"
fi

if [ -n "${KK_PUBLIC_URL:-}" ]; then
  python3 - "$DIR/config.json" "$KK_PUBLIC_URL" <<'PY'
import json, os, sys
path, url = sys.argv[1], sys.argv[2].rstrip("/")
cfg = json.load(open(path, encoding="utf-8"))
cfg["public_url"] = url
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
os.replace(tmp, path)
PY
  chmod 600 "$DIR/config.json"
fi

if [ -n "${KK_ENDPOINT_HOST:-}" ]; then
  python3 - "$DIR/config.json" "$KK_ENDPOINT_HOST" <<'PY'
import json, os, sys
path, host = sys.argv[1], sys.argv[2]
cfg = json.load(open(path, encoding="utf-8"))
cfg["endpoint_host"] = host
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(cfg, f, ensure_ascii=False, indent=2)
os.replace(tmp, path)
PY
  chmod 600 "$DIR/config.json"
fi

if [ ! -f "$DIR/admin.token" ]; then
  (umask 077; python3 -c 'import secrets; print(secrets.token_hex(32))' > "$DIR/admin.token")
fi
chmod 600 "$DIR/admin.token"

if ! python3 -m py_compile "$DIR/kk_control.py" "$DIR/kkctl.py"; then
  echo "FATAL: python compile failed" >&2
  rollback
  exit 1
fi

if command -v caddy >/dev/null 2>&1; then
  if [ -f /etc/caddy/Caddyfile ]; then
    cp -a /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.bak-$TS"
    if python3 "$DIR/patch_caddy.py" /etc/caddy/Caddyfile >/tmp/kk-caddy-patch.log 2>&1; then
      if caddy validate --config /etc/caddy/Caddyfile >/tmp/kk-caddy-validate.log 2>&1; then
        systemctl reload caddy >/dev/null 2>&1 || systemctl restart caddy >/dev/null 2>&1 || true
        echo "caddy=reloaded"
      else
        cp -a "/etc/caddy/Caddyfile.bak-$TS" /etc/caddy/Caddyfile
        echo "caddy=validate_failed file=/tmp/kk-caddy-validate.log"
      fi
    else
      cp -a "/etc/caddy/Caddyfile.bak-$TS" /etc/caddy/Caddyfile
      echo "caddy=patch_failed file=/tmp/kk-caddy-patch.log"
    fi
  else
    HOST=$(python3 - "${KK_PUBLIC_URL:-}" <<'PY'
import sys
from urllib.parse import urlparse
print(urlparse(sys.argv[1]).hostname or "" if len(sys.argv) > 1 else "")
PY
)
    if [ -n "$HOST" ]; then
      mkdir -p /etc/caddy
      cat > /etc/caddy/Caddyfile <<EOF
$HOST {
	encode gzip
	handle /api/v2/admin/* {
		reverse_proxy 127.0.0.1:8098
	}
	handle /api/v2/request* {
		reverse_proxy 127.0.0.1:8098
	}
	handle /api/v2/state {
		reverse_proxy 127.0.0.1:8098
	}
	handle /api/v2/report {
		reverse_proxy 127.0.0.1:8098
	}
	file_server
}
EOF
      systemctl enable --now caddy >/dev/null 2>&1 || true
      systemctl reload caddy >/dev/null 2>&1 || systemctl restart caddy >/dev/null 2>&1 || true
      echo "caddy=created host=$HOST"
    else
      echo "caddy=missing_caddyfile_set_KK_PUBLIC_URL"
    fi
  fi
else
  echo "caddy=missing"
fi

systemctl enable kit-control.service >/dev/null 2>&1 || true
if ! systemctl restart kit-control.service; then
  echo "FATAL: kit-control restart failed" >&2
  rollback
  exit 1
fi
sleep 1
if ! systemctl is-active --quiet kit-control.service; then
  echo "FATAL: kit-control is not active" >&2
  rollback
  exit 1
fi

if ! python3 - "$DIR/admin.token" <<'PY'
import sys, urllib.request
token = open(sys.argv[1], encoding="ascii").read().strip()
req = urllib.request.Request("http://127.0.0.1:8098/api/v2/admin/status", headers={"X-Admin-Token": token})
with urllib.request.urlopen(req, timeout=10) as resp:
    if resp.status != 200:
        raise SystemExit(1)
PY
then
  echo "FATAL: control API health check failed" >&2
  rollback
  exit 1
fi

VERSION=$(cat "$DIR/VERSION" 2>/dev/null || echo unknown)
echo "DEPLOY OK mode=$MODE version=$VERSION"
