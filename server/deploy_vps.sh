#!/bin/sh
# Deploy or update Kiberkit Server control plane on a VPS. POSIX sh.
# Usage: deploy_vps.sh [install|update|auto]
# Env: KK_DIR (default /opt/kiberkit-control), KK_PUBLIC_URL, KK_ENDPOINT_HOST,
#      KK_SERVER_PUBLIC_KEY, KK_AWG_INSTALL (default 1 on install), KK_AWG_DIR,
#      KK_WARP_PRIVATE_KEY / KK_WARP_PUBLIC_KEY (MASQUE credentials for profiles),
#      KK_TLS_MODE (auto default self-signed for IP; plain-http to disable)
set -eu
export DEBIAN_FRONTEND=noninteractive

MODE=${1:-auto}
DIR=${KK_DIR:-/opt/kiberkit-control}
SRC=$(cd "$(dirname "$0")" && pwd)
TS=$(date +%Y%m%d-%H%M%S)
AWG_DIR=${KK_AWG_DIR:-/opt/amnezia}
AWG_IMAGE=amnezia-awg2:latest
AWG_BASE=amneziavpn/amneziawg-go@sha256:cbafc02b8373a83f428272db6d8001b37bc02e6211cbd8c0cb4e2e3759b12b72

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

# Dependency installation on a fresh Debian/Ubuntu VPS.
if command -v apt-get >/dev/null 2>&1; then
  if ! command -v docker >/dev/null 2>&1; then
    apt-get update -qq >/dev/null 2>&1 || apt-get update >/dev/null 2>&1 || true
    apt-get install -y -qq docker.io >/tmp/kk-apt-docker.log 2>&1 || echo "WARN: docker install failed, see /tmp/kk-apt-docker.log" >&2
    systemctl enable --now docker >/dev/null 2>&1 || true
  fi
  if ! command -v caddy >/dev/null 2>&1; then
    apt-get update -qq >/dev/null 2>&1 || apt-get update >/dev/null 2>&1 || true
    apt-get install -y -qq caddy >/tmp/kk-apt-caddy.log 2>&1 || echo "WARN: caddy install failed, see /tmp/kk-apt-caddy.log" >&2
    systemctl enable --now caddy >/dev/null 2>&1 || true
  fi
fi

mkdir -p "$DIR"
BK=""
if [ "$MODE" = "update" ]; then
  BK="$DIR/backups/deploy-$TS"
  mkdir -p "$BK"
  for f in kk_control.py kkctl.py VERSION README.md profile.full.template.yaml profile.template.yaml deploy_vps.sh merge_template.py patch_caddy.py kit-control.service config.example.json tls_manager.py; do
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

for f in kk_control.py kkctl.py VERSION README.md profile.template.yaml profile.full.template.yaml deploy_vps.sh merge_template.py patch_caddy.py dump_profile.py config.example.json tls_manager.py; do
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

ensure_amneziawg() {
  if ! command -v docker >/dev/null 2>&1; then
    echo "amnezia=no_docker"
    return 0
  fi
  if docker inspect amnezia-wg >/dev/null 2>&1; then
    if [ "$(docker inspect -f '{{.State.Running}}' amnezia-wg 2>/dev/null)" != "true" ]; then
      docker start amnezia-wg >/dev/null 2>&1 || true
    fi
    echo "amnezia=existing"
    return 0
  fi
  if [ "${KK_AWG_INSTALL:-1}" = "0" ]; then
    echo "amnezia=skipped"
    return 0
  fi
  if [ ! -f "$SRC/amnezia/Dockerfile" ] || [ ! -f "$SRC/amnezia/start.sh" ]; then
    echo "WARN: server/amnezia files missing; cannot install amnezia-wg" >&2
    return 0
  fi
  echo "amnezia=installing"
  mkdir -p "$AWG_DIR/amnezia-awg2"
  cp -f "$SRC/amnezia/Dockerfile" "$AWG_DIR/amnezia-awg2/Dockerfile"
  cp -f "$SRC/amnezia/start.sh" "$AWG_DIR/start.sh"
  chmod +x "$AWG_DIR/start.sh" 2>/dev/null || true
  if ! docker image inspect "$AWG_IMAGE" >/dev/null 2>&1; then
    if ! docker pull "$AWG_BASE"; then
      echo "FATAL: cannot pull AmneziaWG base image" >&2
      return 1
    fi
    if ! docker build -t "$AWG_IMAGE" -f "$AWG_DIR/amnezia-awg2/Dockerfile" "$AWG_DIR/amnezia-awg2"; then
      echo "FATAL: cannot build AmneziaWG image" >&2
      return 1
    fi
  fi
  if [ ! -f "$AWG_DIR/wg0.conf" ]; then
    PRIV=$(docker run --rm --entrypoint /usr/bin/awg "$AWG_IMAGE" genkey)
    if [ -z "$PRIV" ]; then
      echo "FATAL: awg genkey failed" >&2
      return 1
    fi
    (umask 077; cat > "$AWG_DIR/wg0.conf" <<EOF
[Interface]
ListenPort = 51821
PrivateKey = $PRIV
Jc = 6
Jmin = 10
Jmax = 50
S1 = 70
S2 = 63
S3 = 56
S4 = 12
H1 = 1
H2 = 2
H3 = 3
H4 = 4
EOF
    )
    chmod 600 "$AWG_DIR/wg0.conf"
  fi
  mkdir -p /dev/net
  [ -c /dev/net/tun ] || (mknod /dev/net/tun c 10 200 2>/dev/null || true)
  docker rm -f amnezia-wg >/dev/null 2>&1 || true
  sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
  if [ -d /etc/sysctl.d ]; then
    echo 'net.ipv4.ip_forward=1' > /etc/sysctl.d/99-kiberkit.conf
  fi
  docker run -d --name amnezia-wg --restart unless-stopped --network host \
    --cap-add NET_ADMIN --cap-add SYS_MODULE \
    --device /dev/net/tun:/dev/net/tun \
    -v "$AWG_DIR:/opt/amnezia" \
    --entrypoint /bin/sh "$AWG_IMAGE" /opt/amnezia/start.sh >/dev/null
  i=0
  while [ "$i" -lt 30 ]; do
    if docker exec amnezia-wg awg show wg0 2>/dev/null | grep -q 'public key:'; then
      echo "amnezia=installed"
      return 0
    fi
    i=$((i + 1))
    sleep 1
  done
  echo "FATAL: amnezia-wg did not become ready" >&2
  docker exec amnezia-wg cat /opt/amnezia/start.log 2>/dev/null | tail -30 >&2 || true
  return 1
}

if [ "$MODE" = "install" ]; then
  if ! ensure_amneziawg; then
    rollback
    exit 1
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
warp_private = os.environ.get("KK_WARP_PRIVATE_KEY", "").strip()
warp_public = os.environ.get("KK_WARP_PUBLIC_KEY", "").strip()
if warp_private:
    cfg["warp_private_key"] = warp_private
if warp_public:
    cfg["warp_public_key"] = warp_public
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

if [ -n "${KK_WARP_PRIVATE_KEY:-}" ] || [ -n "${KK_WARP_PUBLIC_KEY:-}" ]; then
  python3 - "$DIR/config.json" <<'PY'
import json, os, sys
path = sys.argv[1]
cfg = json.load(open(path, encoding="utf-8"))
changed = False
for env, key in (("KK_WARP_PRIVATE_KEY", "warp_private_key"), ("KK_WARP_PUBLIC_KEY", "warp_public_key")):
    value = os.environ.get(env, "").strip()
    if value:
        cfg[key] = value
        changed = True
if changed:
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)
    print("warp_keys=updated")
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

TLS_RESULT=/tmp/kk-tls-result.txt
rm -f "$TLS_RESULT"
if python3 "$DIR/tls_manager.py" deploy --base "$DIR" --caddyfile /etc/caddy/Caddyfile --url "${KK_PUBLIC_URL:-}" --mode "${KK_TLS_MODE:-auto}" --result "$TLS_RESULT" >/tmp/kk-tls-deploy.log 2>&1; then
  cat /tmp/kk-tls-deploy.log || true
else
  cat /tmp/kk-tls-deploy.log >&2 || true
  echo "FATAL: TLS deploy failed" >&2
  rollback
  exit 1
fi
TLS_HANDLED=0
if [ -f "$TLS_RESULT" ] && grep -q '^handled=1$' "$TLS_RESULT"; then
  TLS_HANDLED=1
fi

if [ "$TLS_HANDLED" = "1" ]; then
  echo "caddy=managed"
elif command -v caddy >/dev/null 2>&1; then
  FRESH_CADDY=0
  if [ ! -f /etc/caddy/Caddyfile ]; then
    FRESH_CADDY=1
  elif [ "$MODE" = "install" ] && grep -q '/usr/share/caddy' /etc/caddy/Caddyfile 2>/dev/null; then
    FRESH_CADDY=1
  fi
  if [ "$FRESH_CADDY" = "0" ]; then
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
    HOST_SCHEME=$(python3 - "${KK_PUBLIC_URL:-}" <<'PY'
import sys
from urllib.parse import urlparse
u = urlparse(sys.argv[1] if len(sys.argv) > 1 else "")
print((u.hostname or "") + " " + (u.scheme or ""))
PY
)
    SCHEME=$(printf '%s' "$HOST_SCHEME" | awk '{print $2}')
    HOST=$(printf '%s' "$HOST_SCHEME" | awk '{print $1}')
    if [ -n "$HOST" ]; then
      SITE="$HOST"
      if [ "$SCHEME" = "http" ]; then SITE="http://$HOST"; fi
      mkdir -p /etc/caddy /var/www/kit
      cat > /etc/caddy/Caddyfile <<EOF
$SITE {
	root * /var/www/kit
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
	handle /api/v2/info {
		reverse_proxy 127.0.0.1:8098
	}
	handle /api/v2/client/* {
		reverse_proxy 127.0.0.1:8098
	}
	handle /join* {
		reverse_proxy 127.0.0.1:8098
	}
	file_server
}
EOF
      systemctl enable --now caddy >/dev/null 2>&1 || true
      systemctl reload caddy >/dev/null 2>&1 || systemctl restart caddy >/dev/null 2>&1 || true
      echo "caddy=created host=$HOST scheme=${SCHEME:-https}"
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
