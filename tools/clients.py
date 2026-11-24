#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""clients.py - реестр клиентов кита (этап 3.0).

Единый источник истины: data/clients.json (gitignore, содержит секреты).
Legacy-кэши artifacts/kit-tokens.json и artifacts/tg-secrets.json держим
в синхроне, чтобы старые скрипты (make_kit_tokens.py, provision_tg_secrets.py)
не расходились с реестром.

Команды:
  import   собрать реестр из kiberkit/configs + artifacts + SECRETS.local.md
  list     таблица клиентов (слот, имя, статус, кит, last_seen, трафик)
  add      новый клиент: WG-пир на VPS, профиль, токен, MTProto-секрет
  show     карточка клиента
  revoke   отзыв: пир удалён, токен -> 401, профиль убран из раздачи
  rotate   перевыпуск токена (--token) или MTProto-секрета (--tg)
  export   архивы clientN.zip + CLIENTS.md
  share    выдать профиль: персональная ссылка + одноразовый код (3.3)
  unshare  погасить ссылку и код
  issue    выдача под ключ: клиент + профиль + ссылка/код + сообщение (3.6)
  sync     привести VPS к реестру: WG-пиры, токены, USERS MTProto (3.1)
  stats    учёт: awg dump + отчёты -> last_seen, трафик, версия кита (3.1)
  monitor  активность профилей по данным серверного WG-монитора

Меняющие команды по умолчанию работают как --dry-run; применение: --apply.
Исключение: stats пишет только локальный реестр и по умолчанию применяется
(предпросмотр: stats --dry-run).
Секреты в выводе маскируются; полностью - только show --reveal.

Только stdlib. SSH/scp берутся из PATH (ключ уже настроен).
"""

from __future__ import annotations

import argparse
import json
import re
import secrets as rnd
import shutil
import subprocess
import sys
import time
import zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
REG = DATA / "clients.json"
CONFIGS = ROOT / "kiberkit" / "configs"
DIST = ROOT / "kiberkit-client-distr" / "client-profiles"
TOKENS = ROOT / "artifacts" / "kit-tokens.json"
TG = ROOT / "artifacts" / "tg-secrets.json"
STATE = ROOT / "tools" / ".clients_state.json"

VPS = "root@46.226.165.226"
WG_CONF = "/opt/amnezia/wg0.conf"
TOKENS_REMOTE = "/opt/kit-tokens.json"
LEASE_REMOTE = "/opt/kit-leases.json"
ADD_SCRIPT = "/opt/add_wg_client_nopsk.sh"
PEER_CMD = "docker exec amnezia-wg awg show wg0"
INBOX = "/opt/kit-inbox"
DORMANT_DAYS = 30

PORTS = [2443, 2053, 10443]
MT_DIRS = {2443: "/opt/mtproto/config.py",
           2053: "/opt/mtproto-2053/config.py",
           10443: "/opt/mtproto-10443/config.py"}
MT_SERVICES = {2443: "mtprotoproxy",
               2053: "mtprotoproxy-2053",
               10443: "mtprotoproxy-10443"}

PRIVATE_ROOT = "/var/www/kit-private"
DELIVERY_REMOTE = "/opt/kit-delivery.json"
DELIVERY_STATE = "/opt/kit-delivery-state.json"
DELIVERY_LOCAL = ROOT / "artifacts" / "kit-delivery.json"
WG_STATE = "/opt/kit-wg-state.json"
SITE = "https://kiberkit.duckdns.org"
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
TLS_DOMAIN = "www.microsoft.com"
WG_SERVER = "46.226.165.226"
WG_PORT = 51821
RESERVED = {1: "машина владельца", 2: "адрес сервера"}
MIN_SLOT, MAX_SLOT = 3, 254
SCHEMA = 1
KIT_VERSION_FILE = ROOT / "VERSION"

sys.stdout.reconfigure(encoding="utf-8", errors="replace")


# ---------------------------------------------------------------- утилиты

def kit_version() -> str:
    try:
        return KIT_VERSION_FILE.read_text(encoding="utf-8").strip() or "?"
    except Exception:
        return "?"


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def today() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%d")


def mask(value: str, keep: int = 4) -> str:
    if not value:
        return "-"
    return value[:keep] + "…" + ("(%d)" % len(value))


def read_json(path: Path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return default


def write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n",
                   encoding="utf-8", newline="\n")
    tmp.replace(path)


def ssh(cmd: str, check: bool = False) -> subprocess.CompletedProcess:
    res = subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", VPS, cmd],
        capture_output=True, text=True, encoding="utf-8", errors="replace")
    if check and res.returncode != 0:
        raise SystemExit("ssh не выполнил: %s\n%s" % (cmd, (res.stderr or "").strip()))
    return res


def scp_up(local: Path, remote: str) -> None:
    res = subprocess.run(["scp", "-q", str(local), "%s:%s" % (VPS, remote)],
                         capture_output=True, text=True, encoding="utf-8", errors="replace")
    if res.returncode != 0:
        raise SystemExit("scp не выполнил %s -> %s\n%s" % (local, remote, (res.stderr or "").strip()))


def scp_down(remote: str, local: Path) -> None:
    local.parent.mkdir(parents=True, exist_ok=True)
    res = subprocess.run(["scp", "-q", "%s:%s" % (VPS, remote), str(local)],
                         capture_output=True, text=True, encoding="utf-8", errors="replace")
    if res.returncode != 0:
        raise SystemExit("scp не забрал %s\n%s" % (remote, (res.stderr or "").strip()))


def api_probe(token: str, timeout: int = 25) -> tuple[int, dict]:
    import urllib.error
    import urllib.request
    body = json.dumps({"schema": 1, "probe": True, "source": "clients.py"}).encode("utf-8")
    req = urllib.request.Request(
        "https://kiberkit.duckdns.org/api/report", data=body, method="POST",
        headers={"Content-Type": "application/json", "X-Kit-Token": token})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, read_json_body(resp.read())
    except urllib.error.HTTPError as exc:
        return exc.code, read_json_body(exc.read())
    except Exception as exc:  # noqa: BLE001
        return 0, {"error": str(exc)}


def read_json_body(raw: bytes) -> dict:
    try:
        return json.loads(raw.decode("utf-8") or "{}")
    except Exception:
        return {}


def peer_count() -> int | None:
    res = ssh("%s | grep -c '^peer' || true" % PEER_CMD)
    if res.returncode != 0:
        return None
    try:
        return int((res.stdout or "0").strip().splitlines()[-1])
    except Exception:
        return None


def remote_ip_taken(slot: int) -> bool:
    res = ssh("grep -c 'AllowedIPs = 10.8.2.%d/32' %s || true" % (slot, WG_CONF))
    return (res.stdout or "0").strip().splitlines()[-1].strip() not in ("", "0")


def remote_pub_present(pub: str) -> bool:
    if not pub:
        return False
    res = ssh("grep -c 'PublicKey = %s' %s || true" % (pub, WG_CONF))
    return (res.stdout or "0").strip().splitlines()[-1].strip() not in ("", "0")


# ---------------------------------------------------------------- профили

def profile_of(folder_name: str) -> Path | None:
    files = sorted((CONFIGS / folder_name / "profiles").glob("*.yaml"))
    return files[0] if len(files) == 1 else None


def profile_field(text: str, key: str) -> str | None:
    m = re.search(r"^\s*%s:\s*(\S+)\s*$" % re.escape(key), text, re.M)
    return m.group(1) if m else None


def tg_secret_from_file(path: Path) -> str | None:
    try:
        text = path.read_text(encoding="utf-8")
    except Exception:
        return None
    m = re.search(r"secret=ee([0-9a-f]{32})", text)
    return m.group(1) if m else None


def write_mtproto(folder: Path, secret: str) -> None:
    ee = "ee" + secret + TLS_DOMAIN.encode("ascii").hex()
    lines = ["# Telegram MTProto proxy (VPS), fake-TLS",
             "# Add in Telegram: Settings - Advanced - Connection type - Add proxy - MTProto",
             "# The same secret on three ports; enable 'Auto-switch proxy' in Telegram."]
    for port in PORTS:
        lines.append("port %d: tg://proxy?server=%s&port=%d&secret=%s"
                     % (port, WG_SERVER, port, ee))
    (folder / "mtproto.txt").write_text("\n".join(lines) + "\n",
                                        encoding="utf-8", newline="\n")


# ---------------------------------------------------------------- реестр

def empty_registry() -> dict:
    return {"schema": SCHEMA, "updated_at": None, "clients": []}


def migrate_from_sources(prev: dict | None = None) -> dict:
    """Собирает реестр из kiberkit\\configs + artifacts + SECRETS.local.md."""
    tokens = read_json(TOKENS, {}) if isinstance(read_json(TOKENS, {}), dict) else {}
    tgs = read_json(TG, {}) if isinstance(read_json(TG, {}), dict) else {}
    state = read_json(STATE, {}) if isinstance(read_json(STATE, {}), dict) else {}
    prev_by_slot = {}
    for item in (prev or {}).get("clients", []):
        prev_by_slot[(item.get("slot"), item.get("id"))] = item

    out = []
    for folder in sorted(p for p in CONFIGS.glob("client*") if p.is_dir()):
        m = re.fullmatch(r"client(\d+)", folder.name)
        if not m:
            continue
        slot = int(m.group(1))
        prof = profile_of(folder.name)
        if prof is None:
            continue
        text = prof.read_text(encoding="utf-8")
        old = prev_by_slot.get((slot, folder.name)) or {}
        token = tokens.get(folder.name) or read_text(folder / "token.txt")
        tg = tgs.get(folder.name) or tg_secret_from_file(folder / "mtproto.txt")
        issued = old.get("issued_at") or datetime.fromtimestamp(
            folder.stat().st_mtime, timezone.utc).strftime("%Y-%m-%d")
        out.append({
            "id": folder.name,
            "slot": slot,
            "name": old.get("name") or folder.name,
            "contact": old.get("contact") or "",
            "wg": {
                "private_key": profile_field(text, "private-key") or "",
                "public_key": (state.get(str(slot)) or {}).get("pub") or "",
                "ip": "10.8.2.%d" % slot,
            },
            "token": old.get("token") or token or "",
            "tg_secret": old.get("tg_secret") or tg or "",
            "status": old.get("status") or "active",
            "issued_at": issued,
            "kit_version": old.get("kit_version") or kit_version(),
            "last_seen": old.get("last_seen"),
            "traffic_mb": old.get("traffic_mb") or 0,
            "revoked_at": old.get("revoked_at"),
        })
    out.sort(key=lambda c: (c["slot"], c["issued_at"] or ""))
    return {"schema": SCHEMA, "updated_at": now_iso(), "clients": out}


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8").strip()
    except Exception:
        return ""


def load(require_file: bool = False) -> tuple[dict, bool]:
    """Возвращает (реестр, exists). Без файла - миграция в памяти."""
    if REG.is_file():
        data = read_json(REG, None)
        if isinstance(data, dict) and isinstance(data.get("clients"), list):
            return data, True
    data = migrate_from_sources(None)
    if require_file:
        raise SystemExit("нет %s - сначала выполните: python tools\\clients.py import --apply" % REG)
    return data, False


def save(reg: dict) -> None:
    reg["updated_at"] = now_iso()
    reg["schema"] = SCHEMA
    write_json(REG, reg)


def find(reg: dict, slot: int, active_only: bool = False) -> dict | None:
    items = [c for c in reg["clients"] if c.get("slot") == slot]
    if active_only:
        items = [c for c in items if c.get("status") != "revoked"]
    if not items:
        return None
    items.sort(key=lambda c: (c.get("issued_at") or "", c.get("status") == "revoked"))
    return items[-1]


def occupying(reg: dict, slot: int) -> list[dict]:
    return [c for c in reg["clients"]
            if c.get("slot") == slot and c.get("status") != "revoked"]


def artifact_maps(reg: dict) -> tuple[dict, dict]:
    tokens, tgs = {}, {}
    for c in reg["clients"]:
        if c.get("status") == "revoked":
            continue
        if c.get("token"):
            tokens[c["id"]] = c["token"]
        if c.get("tg_secret"):
            tgs[c["id"]] = c["tg_secret"]
    return tokens, tgs


def write_artifacts(reg: dict) -> None:
    tokens, tgs = artifact_maps(reg)
    write_json(TOKENS, dict(sorted(tokens.items())))
    write_json(TG, dict(sorted(tgs.items())))


def upload_tokens(reg: dict) -> None:
    tokens, _ = artifact_maps(reg)
    write_json(TOKENS, dict(sorted(tokens.items())))
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    ssh("cp -p %s %s.bak-%s" % (TOKENS_REMOTE, TOKENS_REMOTE, stamp))
    scp_up(TOKENS, TOKENS_REMOTE)


# ---------------------------------------------------------------- VPS: состояние

def parse_wg_conf(text: str) -> list[dict]:
    """Пиры из wg0.conf: pubkey + слот из AllowedIPs 10.8.2.N/32."""
    peers = []
    for chunk in (text or "").split("[Peer]")[1:]:
        pub = re.search(r"^\s*PublicKey\s*=\s*(\S+)\s*$", chunk, re.M)
        ips = re.search(r"^\s*AllowedIPs\s*=\s*([^\n#]+)", chunk, re.M)
        if not pub:
            continue
        slot = None
        if ips:
            m = re.search(r"10\.8\.2\.(\d+)/32", ips.group(1))
            if m:
                slot = int(m.group(1))
        peers.append({"pub": pub.group(1), "slot": slot})
    return peers


def parse_dump(text: str) -> dict[str, dict]:
    """awg show wg0 dump: pubkey -> endpoint/handshake/rx/tx/слот."""
    peers = {}
    for line in (text or "").splitlines()[1:]:
        f = line.split("\t")
        if len(f) < 8:
            continue
        try:
            handshake, rx, tx = int(f[4]), int(f[5]), int(f[6])
        except ValueError:
            continue
        m = re.search(r"10\.8\.2\.(\d+)/32", f[3])
        peers[f[0]] = {
            "pub": f[0],
            "endpoint": "" if f[2] in ("(none)", "") else f[2],
            "handshake": handshake,
            "rx": rx,
            "tx": tx,
            "slot": int(m.group(1)) if m else None,
        }
    return peers


def read_remote_text(path: str) -> str:
    res = ssh("cat %s 2>/dev/null || true" % path)
    return (res.stdout or "") if res.returncode == 0 else ""


def read_remote_json(path: str) -> dict:
    try:
        data = json.loads(read_remote_text(path) or "{}")
        return data if isinstance(data, dict) else {}
    except Exception:  # noqa: BLE001
        return {}


def remote_reports(limit: int = 90) -> dict[str, dict]:
    """Новейший отчёт на клиента: {client_id: {version, at, file}}."""
    cmd = ('cd %s 2>/dev/null || exit 0; for f in $(ls -1t 2>/dev/null | head -%d); do '
           "printf '== %%s\\n' \"$f\"; "
           "grep -o '\"version\"[[:space:]]*:[[:space:]]*\"[^\"]*\"' \"$f\" | head -1; done"
           % (INBOX, limit))
    res = ssh(cmd)
    out: dict[str, dict] = {}
    current = None
    for line in (res.stdout or "").splitlines():
        line = line.strip()
        if line.startswith("== "):
            current = line[3:].strip()
            continue
        if not current:
            continue
        m = re.search(r'"version"\s*:\s*"([^"]*)"', line)
        if not m:
            continue
        fname = current
        current = None
        fm = re.fullmatch(r"(client\d+)-(\d{8})-(\d{6})\.json", fname)
        if not fm:
            continue
        try:
            at = datetime.strptime(fm.group(2) + fm.group(3), "%Y%m%d%H%M%S").replace(tzinfo=timezone.utc)
        except ValueError:
            at = None
        cid = fm.group(1)
        prev = out.get(cid)
        if prev is None or (at and prev.get("at") and at > prev["at"]):
            out[cid] = {"version": m.group(1), "at": at, "file": fname}
    return out


def mt_users(reg: dict, remote_text: str) -> list[tuple[str, str]]:
    """USERS: чужие записи с VPS (владелец) + активные клиенты реестра."""
    active = sorted((c["id"], c.get("tg_secret") or "") for c in reg["clients"]
                    if c.get("status") != "revoked" and c.get("tg_secret"))
    names = {k for k, _ in active}
    foreign: list[tuple[str, str]] = []
    for key, val in re.findall(r'"([^"]+)"\s*:\s*"([0-9a-f]{32})"', remote_text or ""):
        if key in names or re.fullmatch(r"client\d+", key):
            continue
        if (key, val) not in foreign:
            foreign.append((key, val))
    return foreign + active


def mt_config(port: int, users: list[tuple[str, str]]) -> str:
    body = ",\n".join('    "%s": "%s"' % (k, v) for k, v in users)
    return ("PORT = %d\n"
            "USERS = {\n%s\n}\n"
            "PREFER_IPV6 = False\n"
            "USE_MIDDLE_PROXY = True\n"
            "VERBOSE = False\n"
            'TLS_DOMAIN = "%s"\n' % (port, body, TLS_DOMAIN))


# ---------------------------------------------------------------- пакеты

def zip_client(client_id: str) -> Path:
    folder = CONFIGS / client_id
    if not folder.is_dir():
        raise SystemExit("нет папки %s" % folder)
    DIST.mkdir(parents=True, exist_ok=True)
    path = DIST / (client_id + ".zip")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as zf:
        for item in sorted(folder.rglob("*")):
            if item.is_file():
                zf.write(item, arcname=client_id + "/" + item.relative_to(folder).as_posix())
    update_checksums()
    return path


def update_checksums() -> None:
    import hashlib
    lines = ["# sha256 of client profile archives, built " + now_iso()]
    for zpath in sorted(DIST.glob("client*.zip")):
        digest = hashlib.sha256(zpath.read_bytes()).hexdigest()
        lines.append("%s  %s" % (digest, zpath.name))
        prof = profile_of(zpath.stem)
        if prof:
            lines.append("%s  %s/%s" % (hashlib.sha256(prof.read_bytes()).hexdigest(),
                                        zpath.stem, prof.name))
    (DIST / "CHECKSUMS.txt").write_text("\n".join(lines) + "\n",
                                       encoding="utf-8", newline="\n")


def write_clients_md(reg: dict) -> Path:
    rows = ["| слот | id | имя | контакт | статус | WG IP | кит | выдан | last_seen | МБ |",
            "|---|---|---|---|---|---|---|---|---|---|"]
    for c in sorted(reg["clients"], key=lambda x: x["slot"]):
        rows.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            c["slot"], c["id"], c.get("name") or "", c.get("contact") or "",
            c.get("status") or "", (c.get("wg") or {}).get("ip") or "",
            c.get("kit_version") or "", c.get("issued_at") or "",
            c.get("last_seen") or "-", c.get("traffic_mb") or 0))
    text = ("# CLIENTS - реестр доступа (генерируется tools\\clients.py, в git не идёт)\n\n"
            + "\n".join(rows) + "\n\nОбновлено: %s\n" % now_iso())
    path = ROOT / "CLIENTS.md"
    path.write_text(text, encoding="utf-8", newline="\n")
    return path


# ---------------------------------------------------------------- VPS: пиры

def strip_peer_block(text: str, pubkey: str) -> tuple[str, bool]:
    chunks = text.split("[Peer]")
    if len(chunks) < 2:
        return text, False
    kept = [chunks[0]]
    removed = False
    for chunk in chunks[1:]:
        if re.search(r"^\s*PublicKey\s*=\s*%s\s*$" % re.escape(pubkey), chunk, re.M):
            removed = True
            prev = kept[-1]
            lines = prev.rstrip("\n").split("\n")
            while lines and re.match(r"^\s*#\s*client\d+", lines[-1]):
                lines.pop()
            kept[-1] = "\n".join(lines).rstrip("\n") + "\n"
            continue
        kept.append(chunk)
    if not removed:
        return text, False
    return "[Peer]".join(kept), True


def remove_peer(slot: int, pubkey: str, dry: bool) -> bool:
    if dry:
        print("  [dry] VPS: awg set wg0 peer %s remove; правка %s" % (mask(pubkey, 6), WG_CONF))
        return True
    if not pubkey:
        print("  ! неизвестен public key слота %d - пропускаю удаление пира" % slot)
        return False
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    ssh("cp -p %s %s.bak-%s" % (WG_CONF, WG_CONF, stamp), check=True)
    tmp = Path(DATA) / "tmp" / ("wg0-%s.conf" % stamp)
    scp_down(WG_CONF, tmp)
    text = tmp.read_text(encoding="utf-8")
    new_text, removed = strip_peer_block(text, pubkey)
    if not removed:
        print("  ! пир не найден в %s (возможно, уже удалён)" % WG_CONF)
    else:
        tmp.write_text(new_text, encoding="utf-8", newline="")
        scp_up(tmp, WG_CONF)
        tmp.unlink(missing_ok=True)
    res = ssh("docker exec amnezia-wg awg set wg0 peer %s remove" % pubkey)
    if res.returncode != 0:
        print("  ! live-удаление пира: %s" % (res.stderr or "").strip())
    print("  VPS: пир %s удалён (бэкап %s.bak-%s)" % (mask(pubkey, 6), WG_CONF, stamp))
    return removed


def add_peer(slot: int) -> tuple[str, str] | None:
    res = ssh("sh %s %d" % (ADD_SCRIPT, slot))
    out = (res.stdout or "") + (res.stderr or "")
    m_priv = re.search(r"PRIVATE KEY \(for client \d+\):\s*(\S+)", out)
    m_pub = re.search(r"PUBLIC KEY:\s*(\S+)", out)
    if res.returncode != 0 or not m_priv or not m_pub:
        print("  ! не удалось добавить пир на VPS:")
        print("    " + "\n    ".join(out.strip().splitlines()[-6:]))
        return None
    return m_priv.group(1), m_pub.group(1)


# ---------------------------------------------------------------- команды

def cmd_import(args) -> int:
    reg, exists = load()
    fresh = migrate_from_sources(reg if exists else None)
    slots = [c["slot"] for c in fresh["clients"]]
    print("источники: kiberkit\\configs=%d, токенов=%d, tg-секретов=%d"
          % (len(slots), len(read_json(TOKENS, {})), len(read_json(TG, {}))))
    print("реестр: %s | слотов %d -> %d"
          % (REG, len(reg["clients"]) if exists else 0, len(fresh["clients"])))
    for c in fresh["clients"]:
        print("  client%-3d ip=%-11s token=%-14s tg=%-14s %s"
              % (c["slot"], c["wg"]["ip"], mask(c["token"]), mask(c["tg_secret"]),
                 c["status"]))
    if not args.apply:
        print("\n[dry-run] запись не выполнена; повторите с --apply")
        return 0
    save(fresh)
    write_artifacts(fresh)
    print("\nзаписано: %s (%d клиентов)" % (REG, len(fresh["clients"])))
    return 0


def cmd_list(args) -> int:
    reg, exists = load()
    if not exists:
        print("(реестр ещё не создан - данные из источников; "
              "python tools\\clients.py import --apply)")
    items = [c for c in reg["clients"] if args.all or c.get("status") != "revoked"]
    if args.by_seen:
        items.sort(key=lambda c: (bool(c.get("last_seen")), c.get("last_seen") or ""))
    else:
        items.sort(key=lambda c: c["slot"])
    print("слот  id        имя                статус   кит    last_seen             МБ   WG IP")
    for c in items:
        print("%-5s %-9s %-18s %-8s %-6s %-21s %-4s %s" % (
            c["slot"], c["id"], (c.get("name") or "")[:18], c.get("status") or "",
            c.get("kit_version") or "", c.get("last_seen") or "-",
            c.get("traffic_mb") or 0, (c.get("wg") or {}).get("ip") or ""))
    active = [c for c in reg["clients"] if c.get("status") != "revoked"]
    revoked = [c for c in reg["clients"] if c.get("status") == "revoked"]
    taken = {c["slot"] for c in active}
    free = [n for n in range(MIN_SLOT, 33) if n not in taken]
    print("\nвсего: %d активных, %d отозванных | свободные слоты 3..32: %s"
          % (len(active), len(revoked), ", ".join(map(str, free)) or "-"))
    return 0


def cmd_show(args) -> int:
    reg, _ = load()
    c = find(reg, args.slot)
    if not c:
        print("слот %d не найден в реестре" % args.slot)
        return 1
    wg = c.get("wg") or {}
    prof = profile_of(c["id"])
    archive = DIST / (c["id"] + ".zip")
    print("клиент %s / слот %d" % (c["id"], c["slot"]))
    print("  имя        %s" % (c.get("name") or "-"))
    print("  контакт    %s" % (c.get("contact") or "-"))
    print("  статус     %s%s" % (c.get("status") or "-",
                                 " (" + c["revoked_at"] + ")" if c.get("revoked_at") else ""))
    print("  WG         %s  peer %s" % (wg.get("ip") or "-", wg.get("public_key") or "-"))
    if args.reveal:
        print("  приватный  %s" % (wg.get("private_key") or "-"))
        print("  токен      %s" % (c.get("token") or "-"))
        print("  TG-секрет  %s" % (c.get("tg_secret") or "-"))
    else:
        print("  токен      %s   (полностью: show --slot %d --reveal)"
              % (mask(c.get("token"), 6), c["slot"]))
        print("  TG-секрет  %s" % mask(c.get("tg_secret"), 6))
    print("  выдан      %s | кит %s | last_seen %s | трафик %s МБ"
          % (c.get("issued_at") or "-", c.get("kit_version") or "-",
             c.get("last_seen") or "-", c.get("traffic_mb") or 0))
    d = c.get("delivery") or {}
    if d.get("token"):
        print("  выдача     %s | скачано %s/%s%s"
              % (delivery_link(c["id"], d["token"]) if args.reveal else "ссылка " + mask(d["token"], 6),
                 d.get("downloads") or 0, d.get("max_downloads") or 0,
                 " | код использован" if d.get("code_used_at") else ""))
        print("  до         %s | код %s"
              % (d.get("expires_at") or "-",
                 d.get("code") if args.reveal else mask(d.get("code"), 2)))
    else:
        print("  выдача     нет (share --slot %d --apply)" % c["slot"])
    print("  профиль    %s" % (prof if prof else "нет папки в kiberkit\\configs"))
    print("  архив      %s" % (archive if archive.is_file() else "не собран (export)"))
    return 0


def free_slot_valid(reg: dict, slot: int) -> str | None:
    if slot in RESERVED:
        return "слот %d зарезервирован (%s)" % (slot, RESERVED[slot])
    if not (MIN_SLOT <= slot <= MAX_SLOT):
        return "слот вне диапазона %d..%d" % (MIN_SLOT, MAX_SLOT)
    busy = occupying(reg, slot)
    if busy:
        return "слот %d занят (%s, %s)" % (slot, busy[-1]["id"], busy[-1].get("status"))
    if (CONFIGS / ("client%d" % slot)).is_dir():
        return "папка kiberkit\\configs\\client%d уже существует" % slot
    return None


def pick_template(reg: dict, slot: int, prefer: int | None) -> tuple[Path, int] | None:
    order = [prefer] if prefer else []
    order += sorted((c["slot"] for c in reg["clients"]
                     if c.get("status") != "revoked" and c["slot"] != slot),
                    reverse=True)
    for n in order:
        folder = CONFIGS / ("client%d" % n)
        if n and folder.is_dir() and profile_of(folder.name):
            return folder, n
    return None


def cmd_add(args) -> int:
    reg, exists = load()
    problem = free_slot_valid(reg, args.slot)
    if problem and not args.force:
        print("отказ: %s" % problem)
        print("если нужен перезалив слота - повторите с --force")
        return 1
    tpl = pick_template(reg, args.slot, args.template)
    if not tpl:
        print("отказ: не найден шаблон профиля в kiberkit\\configs")
        return 1
    tpl_folder, tpl_slot = tpl
    apply = args.apply and not args.dry_run
    client_id = "client%d" % args.slot
    ip = "10.8.2.%d" % args.slot

    print("%s: слот %d (%s), шаблон client%d"
          % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)", args.slot, client_id, tpl_slot))
    print("  WG:      %s, пир на VPS через %s" % (ip, ADD_SCRIPT))
    print("  профиль: kiberkit\\configs\\%s (ip + private-key), token.txt, mtproto.txt"
          % client_id)
    print("  токен:   новый 32 симв., TG-секрет: новый 32 hex")
    print("  VPS:     %s + backup, %s (scp)" % (WG_CONF, TOKENS_REMOTE))
    print("  реестр:  %s, artifacts\\kit-tokens.json, artifacts\\tg-secrets.json" % REG)
    if args.skip_promote:
        print("  раздача:  не пересобирается (--skip-promote)")
    else:
        print("  сборка:  build_profiles.py --write -> tools\\promote_profiles.ps1")
    if not apply:
        print("\n[dry-run] ничего не изменено; применение: --apply")
        return 0

    if not reg.get("clients"):
        reg = migrate_from_sources(reg)

    if args.force and (CONFIGS / client_id).is_dir():
        stash = DATA / "backup" / ("%s-%s" % (client_id, datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")))
        stash.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(CONFIGS / client_id), str(stash))
        print("  старый %s перемещён в %s" % (client_id, stash))

    if remote_ip_taken(args.slot):
        print("отказ: на VPS уже занят %s/32 - сначала revoke старого пира" % ip)
        return 1

    keys = add_peer(args.slot)
    if not keys:
        return 1
    priv, pub = keys
    print("  VPS: пир добавлен, pub=%s" % mask(pub, 8))

    try:
        dst = CONFIGS / client_id
        shutil.copytree(tpl_folder, dst)
        prof = profile_of(client_id)
        if prof is None:
            raise SystemExit("после копирования нет единственного yaml")
        text = prof.read_text(encoding="utf-8")
        old_ip = "ip: 10.8.2.%d/24" % tpl_slot
        if old_ip not in text:
            raise SystemExit("в шаблоне нет строки %r" % old_ip)
        text = text.replace(old_ip, "ip: 10.8.2.%d/24" % args.slot)
        old_priv = profile_field(text, "private-key")
        if not old_priv:
            raise SystemExit("в шаблоне нет private-key")
        text = text.replace(old_priv, priv)
        prof.write_text(text, encoding="utf-8", newline="")
        token = rnd.token_urlsafe(24)
        tg_secret = rnd.token_hex(16)
        (dst / "token.txt").write_text(token + "\n", encoding="utf-8", newline="\n")
        write_mtproto(dst, tg_secret)
    except Exception as exc:  # noqa: BLE001
        print("  ! локальная часть не собралась (%s) - откатываю пир" % exc)
        remove_peer(args.slot, pub, dry=False)
        if (CONFIGS / client_id).is_dir():
            shutil.rmtree(CONFIGS / client_id, ignore_errors=True)
        return 1

    entry = {
        "id": client_id,
        "slot": args.slot,
        "name": args.name,
        "contact": args.contact or "",
        "wg": {"private_key": priv, "public_key": pub, "ip": ip},
        "token": token,
        "tg_secret": tg_secret,
        "status": "active",
        "issued_at": today(),
        "kit_version": kit_version(),
        "last_seen": None,
        "traffic_mb": 0,
        "revoked_at": None,
    }
    reg["clients"].append(entry)
    reg["clients"].sort(key=lambda c: (c["slot"], c.get("issued_at") or ""))
    save(reg)
    write_artifacts(reg)
    upload_tokens(reg)
    print("  реестр+кэши записаны, токены загружены на VPS")

    if not args.skip_promote:
        py = subprocess.run([sys.executable, str(ROOT / "tools" / "build_profiles.py"), "--write"],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
        print("  build_profiles --write: %s" % (py.stdout or py.stderr or "").strip().splitlines()[-1:])
        ps = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                             "-File", str(ROOT / "tools" / "promote_profiles.ps1")],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
        tail = [l for l in (ps.stdout or "").splitlines() if l.strip()][-2:]
        print("  promote: %s" % (" | ".join(tail) or "нет вывода"))
        if ps.returncode != 0:
            print("  ! promote не прошёл - откат: tools\\rollback_profiles.ps1")

    peers = peer_count()
    print("\nготово: %s, токен %s, TG %s | пиров на VPS: %s"
          % (client_id, mask(token, 6), mask(tg_secret, 6), peers))
    print("дальше: show --slot %d --reveal | export --slot %d | 3.1 sync (USERS в MTProto)"
          % (args.slot, args.slot))
    return 0


def cmd_unbind(args) -> int:
    reg, _ = load()
    c = find(reg, args.slot)
    if not c:
        print("слот %d: клиента нет" % args.slot)
        return 1
    client = c["id"]
    leases = read_remote_json(LEASE_REMOTE)
    if not isinstance(leases, dict):
        leases = {}
    entry = leases.get(client)
    if not entry:
        print("аренда %s не найдена (профиль свободен)" % client)
        return 0
    host = (entry or {}).get("host") or "?"
    machine = (entry or {}).get("machine") or "?"
    if not (args.apply and not args.dry_run):
        print("ПЛАН: снять аренду %s (сейчас %s, machine %s...)" % (client, host, str(machine)[:8]))
        print("[dry-run] применение: --apply")
        return 0
    del leases[client]
    DATA.mkdir(parents=True, exist_ok=True)
    tmp = DATA / "leases.tmp.json"
    tmp.write_text(json.dumps(leases, ensure_ascii=False), encoding="utf-8")
    scp_up(tmp, LEASE_REMOTE)
    try:
        tmp.unlink()
    except OSError:
        pass
    print("аренда %s снята (была на %s) — профиль можно ставить на другой ПК" % (client, host))
    return 0


def cmd_revoke(args) -> int:
    reg, exists = load()
    c = find(reg, args.slot, active_only=True)
    if not c:
        print("слот %d: активного клиента нет" % args.slot)
        return 1
    apply = args.apply and not args.dry_run
    old_token = c.get("token") or ""
    pub = (c.get("wg") or {}).get("public_key") or ""
    client_id = c["id"]
    print("%s: отзыв %s (слот %d)" % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)",
                                      client_id, args.slot))
    print("  VPS: пир %s remove, правка %s (с backup)" % (mask(pub, 6), WG_CONF))
    print("  VPS: токен убрать из %s -> /api/report 401" % TOKENS_REMOTE)
    print("  локально: статус revoked, папка -> data\\revoked\\, zip из раздачи, rebuild")
    print("  TG: секрет уходит из кэша; USERS обновляет 3.1 sync")
    if not apply:
        print("\n[dry-run] ничего не изменено; применение: --apply")
        return 0

    before = peer_count()
    remove_peer(args.slot, pub, dry=False)
    c["status"] = "revoked"
    c["revoked_at"] = now_iso()
    c["token"] = old_token
    c["tg_secret"] = c.get("tg_secret") or ""
    d = c.get("delivery") or {}
    if d.get("token") and not args.keep_files:
        ssh("rm -rf %s/%s" % (PRIVATE_ROOT, d["token"]))
        c.pop("delivery", None)
        print("  выдача профиля: ссылка и код погашены")
    save(reg)
    write_artifacts(reg)
    upload_tokens(reg)
    publish_delivery(reg)

    folder = CONFIGS / client_id
    if folder.is_dir() and not args.keep_files:
        stash = DATA / "revoked" / ("%s-%s" % (client_id, datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")))
        stash.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(folder), str(stash))
        print("  папка конфига -> %s" % stash)
    staged = ROOT / "build" / "profiles" / client_id
    if staged.is_dir():
        shutil.rmtree(staged, ignore_errors=True)
    zip_path = DIST / (client_id + ".zip")
    if zip_path.is_file():
        zip_path.unlink()
        update_checksums()
        print("  из раздачи убран %s.zip" % client_id)

    if not args.skip_promote:
        py = subprocess.run([sys.executable, str(ROOT / "tools" / "build_profiles.py"), "--write"],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
        ps = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                             "-File", str(ROOT / "tools" / "promote_profiles.ps1")],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
        tail = [l for l in (ps.stdout or "").splitlines() if l.strip()][-2:]
        print("  promote: %s" % (" | ".join(tail) or "нет вывода"))

    after = peer_count()
    print("\nпиров на VPS: %s -> %s" % (before, after))
    if args.verify and old_token:
        code, payload = api_probe(old_token)
        print("  /api/report с отозванным токеном: HTTP %s %s"
              % (code, payload.get("error") or ""))
        if code != 401:
            print("  ! ожидался 401 - проверьте %s на VPS" % TOKENS_REMOTE)
            return 1
    return 0


def cmd_rotate(args) -> int:
    reg, _ = load()
    c = find(reg, args.slot, active_only=True)
    if not c:
        print("слот %d: активного клиента нет" % args.slot)
        return 1
    if not args.token and not args.tg:
        print("укажите --token или --tg")
        return 1
    if args.token and args.tg:
        print("--token и --tg взаимоисключающие")
        return 1
    apply = args.apply and not args.dry_run
    kind = "токен отчётов" if args.token else "MTProto-секрет"
    print("%s: перевыпуск %s для %s (слот %d)"
          % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)", kind, c["id"], args.slot))
    if not apply:
        print("  старый %s -> станет недействительным" % kind)
        print("\n[dry-run] ничего не изменено; применение: --apply")
        return 0

    folder = CONFIGS / c["id"]
    old_token = c.get("token") or ""
    if args.token:
        new = rnd.token_urlsafe(24)
        c["token"] = new
        if folder.is_dir():
            (folder / "token.txt").write_text(new + "\n", encoding="utf-8", newline="\n")
        save(reg)
        upload_tokens(reg)
        if profile_of(c["id"]) and not args.skip_promote:
            zip_client(c["id"])
            print("  архив %s.zip пересобран" % c["id"])
        print("  новый токен: %s (полностью: show --slot %d --reveal)"
              % (mask(new, 6), args.slot))
        if args.verify:
            code, payload = api_probe(old_token)
            print("  старый токен -> HTTP %s" % code)
            if code != 401:
                print("  ! ожидался 401")
                return 1
            code2, payload2 = api_probe(new)
            print("  новый токен -> HTTP %s" % code2)
            if code2 == 200 and payload2.get("saved"):
                ssh("rm -f /opt/kit-inbox/%s" % payload2["saved"])
                print("  пробный отчёт удалён из /opt/kit-inbox")
            return 0 if code2 == 200 else 1
    else:
        new = rnd.token_hex(16)
        c["tg_secret"] = new
        if folder.is_dir():
            write_mtproto(folder, new)
        save(reg)
        write_artifacts(reg)
        print("  новый секрет: %s" % mask(new, 6))
        print("  опубликовать в MTProto: python tools\\provision_tg_secrets.py --upload (3.1 sync автоматизирует)")
    return 0


def cmd_export(args) -> int:
    reg, exists = load()
    if not exists:
        print("(реестр не создан - экспорт из источников)")
    if args.slot:
        c = find(reg, args.slot)
        if not c:
            print("слот %d не найден" % args.slot)
            return 1
        path = zip_client(c["id"])
        print("собран %s" % path)
    else:
        if args.dry_run:
            print("[dry-run] пересборка всех архивов + CLIENTS.md пропущена")
            return 0
        ps = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                             "-File", str(ROOT / "tools" / "package_client_profiles.ps1")],
                            capture_output=True, text=True, encoding="utf-8", errors="replace")
        print((ps.stdout or ps.stderr or "").strip())
    md = write_clients_md(reg) if not args.dry_run else ROOT / "CLIENTS.md"
    print("таблица: %s" % md)
    return 0


# ---------------------------------------------------------------- 3.1 sync/stats

def cmd_sync(args) -> int:
    reg, _ = load(require_file=True)
    active = [c for c in reg["clients"] if c.get("status") != "revoked"]
    by_pub = {}
    for c in active:
        pub = (c.get("wg") or {}).get("public_key") or ""
        if pub:
            by_pub[pub] = c
    no_pub = [c for c in active if not ((c.get("wg") or {}).get("public_key"))]
    apply = args.apply and not args.dry_run
    print("%s: сверка VPS с реестром (%d активных)"
          % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)", len(active)))
    if no_pub:
        print("  ! без public key: %s (пересоздайте через add/import)"
              % ", ".join(c["id"] for c in no_pub))

    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    tmp = DATA / "tmp" / ("wg0-sync-%s.conf" % stamp)
    scp_down(WG_CONF, tmp)
    conf_text = tmp.read_text(encoding="utf-8")
    conf_peers = parse_wg_conf(conf_text)
    conf_pubs = {p["pub"] for p in conf_peers}
    live = parse_dump(ssh(PEER_CMD + " dump").stdout)

    missing_conf = [c for c in active if (c.get("wg") or {}).get("public_key")
                    and c["wg"]["public_key"] not in conf_pubs]
    need_live = [c for c in active if (c.get("wg") or {}).get("public_key")
                 and c["wg"]["public_key"] not in live]
    orphans = {}
    for p in conf_peers + list(live.values()):
        if p.get("slot") and p["slot"] != 1 and p["pub"] not in by_pub:
            orphans[p["pub"]] = p

    print("  WG: пиров в %s = %d, live = %d, в реестре = %d"
          % (WG_CONF, len(conf_peers), len(live), len(by_pub)))
    for c in missing_conf:
        print("    + в конфиг: %s (10.8.2.%d)" % (c["id"], c["slot"]))
    for c in need_live:
        print("    + live:     %s (10.8.2.%d)" % (c["id"], c["slot"]))
    for p in orphans.values():
        print("    - лишний:   слот %s (%s)%s"
              % (p.get("slot"), mask(p["pub"], 6),
                 "" if args.prune else " [для удаления: --prune]"))
    if not (missing_conf or need_live or orphans):
        print("    синхронно")

    if apply and missing_conf:
        ssh("cp -p %s %s.bak-%s" % (WG_CONF, WG_CONF, stamp), check=True)
        add_text = "".join(
            "\n[Peer]\n# %s (sync %s)\nPublicKey = %s\nAllowedIPs = 10.8.2.%d/32\n"
            % (c["id"], stamp, c["wg"]["public_key"], c["slot"]) for c in missing_conf)
        tmp.write_text(conf_text.rstrip("\n") + "\n" + add_text,
                       encoding="utf-8", newline="")
        scp_up(tmp, WG_CONF)
        print("  VPS: дописано в %s: %d (бэкап .bak-%s)"
              % (WG_CONF, len(missing_conf), stamp))

    if apply:
        for c in need_live:
            res = ssh("docker exec amnezia-wg awg set wg0 peer %s allowed-ips 10.8.2.%d/32"
                      % (c["wg"]["public_key"], c["slot"]))
            if res.returncode != 0:
                print("  ! live %s: %s" % (c["id"], (res.stderr or "").strip()))
        if args.prune:
            for p in orphans.values():
                remove_peer(p.get("slot") or 0, p["pub"], dry=False)
    tmp.unlink(missing_ok=True)

    local_tokens, _ = artifact_maps(reg)
    remote_tokens = read_remote_json(TOKENS_REMOTE)
    tok_diff = set(remote_tokens.items()) != set(local_tokens.items())
    print("  токены: локально %d, VPS %d%s"
          % (len(local_tokens), len(remote_tokens),
             "  -> обновить" if tok_diff else "  синхронно"))
    if apply and tok_diff:
        write_artifacts(reg)
        upload_tokens(reg)
        print("  VPS: %s обновлён (бэкап рядом), отозванные токены дают 401" % TOKENS_REMOTE)

    remote_main = read_remote_text(MT_DIRS[PORTS[0]])
    if not remote_main.strip():
        print("  ! MTProto: не прочитал %s - раздел пропущен" % MT_DIRS[PORTS[0]])
    else:
        users = mt_users(reg, remote_main)
        changed = [port for port in PORTS
                   if read_remote_text(MT_DIRS[port]).strip() != mt_config(port, users).strip()]
        if not changed:
            print("  MTProto: конфиги совпадают (%d пользователей)" % len(users))
        else:
            print("  MTProto: обновить порты %s (%d пользователей)"
                  % (", ".join(map(str, changed)), len(users)))
            if apply:
                for port in changed:
                    local = ROOT / "artifacts" / ("mtproto_config_%d.py" % port)
                    local.write_text(mt_config(port, users), encoding="utf-8", newline="\n")
                    ssh("cp -p %s %s.bak-%s" % (MT_DIRS[port], MT_DIRS[port], stamp))
                    scp_up(local, MT_DIRS[port])
                services = " ".join(MT_SERVICES[p] for p in changed)
                res = ssh("systemctl restart %s; sleep 2; systemctl is-active %s"
                          % (services, services))
                print("  MTProto: %s -> %s"
                      % (services, (res.stdout or "").strip().replace("\n", " / ")))

    peers = peer_count()
    print("\nитог: пиров на VPS = %s" % peers)
    if apply and peers is not None:
        owner = 1 if any(p.get("slot") == 1 for p in conf_peers) else 0
        expected = len(by_pub) + owner
        if expected and peers != expected:
            print("  ! ожидалось %d (реестр %d + владелец %d); лишние: sync --prune"
                  % (expected, len(by_pub), owner))
    if not apply:
        print("[dry-run] VPS не изменён; применение: --apply")
    return 0


def cmd_stats(args) -> int:
    reg, _ = load(require_file=True)
    active = [c for c in reg["clients"] if c.get("status") != "revoked"]
    if not active:
        print("в реестре нет активных клиентов")
        return 1
    mono = read_remote_json(WG_STATE)
    fresh = bool(mono.get("peers")) and (
        int(time.time()) - int(mono.get("updated_ts") or 0) < 900)
    if fresh:
        dump = {}
        for slot, p in (mono.get("peers") or {}).items():
            dump[p.get("pub") or ""] = {
                "pub": p.get("pub") or "",
                "handshake": int(p.get("last_handshake") or 0),
                "rx": int(p.get("rx") or 0),
                "tx": int(p.get("tx") or 0),
                "slot": int(slot),
                "endpoint": p.get("endpoint") or "",
            }
        print("источник WG: монитор VPS (%s)" % (mono.get("updated_at") or "?"))
    else:
        dump = parse_dump(ssh(PEER_CMD + " dump").stdout)
        print("источник WG: live dump (монитор старше 15 мин или не установлен)")
    reports = remote_reports()
    dstate = read_remote_json(DELIVERY_STATE)
    d_tokens = dstate.get("tokens") or {}
    d_used = dstate.get("used_codes") or {}
    now = datetime.now(timezone.utc)
    rows = []
    for c in active:
        wg = c.get("wg") or {}
        info = dump.get(wg.get("public_key") or "")
        rep = reports.get(c["id"]) or {}
        d = c.get("delivery") or {}
        if d.get("token"):
            st = d_tokens.get(d["token"]) or {}
            d["downloads"] = int(st.get("downloads") or 0)
            if st.get("last"):
                d["last_download_at"] = datetime.fromtimestamp(
                    int(st["last"]), timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            if d.get("code") and d.get("code") in d_used:
                d["code_used_at"] = datetime.fromtimestamp(
                    int(d_used[d["code"]]), timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        seen = None
        if info and info.get("handshake"):
            seen = datetime.fromtimestamp(info["handshake"], timezone.utc)
        if rep.get("at") and (seen is None or rep["at"] > seen):
            seen = rep["at"]
        acc = c.get("traffic_acc") or 0
        cur = c.get("traffic_bytes")
        if info:
            total = info["rx"] + info["tx"]
            acc += total if (cur is None or total < cur) else total - cur
            cur = total
        new = {
            "last_seen": seen.strftime("%Y-%m-%dT%H:%M:%SZ") if seen else c.get("last_seen"),
            "traffic_mb": round(acc / 1048576.0, 1) if cur is not None else (c.get("traffic_mb") or 0),
            "traffic_bytes": cur,
            "traffic_acc": acc,
        }
        if rep.get("version"):
            new["kit_version"] = rep["version"]
        c["_new"] = new
        days = (now - seen).days if seen else None
        state = "никогда" if seen is None else ("спящий" if days > DORMANT_DAYS else "активен")
        rows.append((c, seen, days, state, info))

    rows.sort(key=lambda r: (r[1] is None, r[1] or now))
    print("слот  id        last_seen             дней  МБ     кит    состояние")
    for c, seen, days, state, info in rows:
        new = c["_new"]
        print("%-5s %-9s %-21s %-5s %-6s %-6s %s" % (
            c["slot"], c["id"],
            seen.strftime("%Y-%m-%d %H:%M") if seen else "-",
            "-" if days is None else days,
            new["traffic_mb"], new.get("kit_version") or c.get("kit_version") or "-",
            state))
    live_n = sum(1 for r in rows if r[4])
    print("\nlive-пиров: %d из %d | отчётов в %s: %d"
          % (live_n, len(rows), INBOX, len(reports)))
    shared = [r[0] for r in rows if (r[0].get("delivery") or {}).get("token")]
    if shared:
        print("выдачи профилей: %d, скачиваний %d"
              % (len(shared), sum(int((c.get("delivery") or {}).get("downloads") or 0)
                                  for c in shared)))
    if args.dry_run:
        print("[dry-run] реестр не изменён; применение: без --dry-run")
        return 0

    changed = 0
    for c, seen, days, state, info in rows:
        new = c.pop("_new")
        if any(c.get(k) != v for k, v in new.items()):
            changed += 1
        c.update(new)
    save(reg)
    path = write_clients_md(reg)
    print("реестр обновлён: %d клиентов, изменений %d | %s" % (len(rows), changed, path.name))
    return 0


def cmd_monitor(args) -> int:
    reg, _ = load()
    names = {str(c["slot"]): c["id"] for c in reg["clients"]
             if c.get("status") != "revoked"}
    mono = read_remote_json(WG_STATE)
    peers = mono.get("peers") or {}
    if not peers:
        print("монитор не установлен: нет %s (tools\\vps\\deploy_monitor.sh)" % WG_STATE)
        return 1
    now = int(time.time())
    age = (now - int(mono.get("updated_ts") or 0)) // 60
    print("WG-монитор: %s (%s мин назад), пиров %d"
          % (mono.get("updated_at") or "?", age, len(peers)))
    rows = []
    for slot, p in peers.items():
        if int(slot) == 1:
            continue
        hs = int(p.get("last_handshake") or 0)
        rows.append((int(slot), hs, p))
    rows.sort(key=lambda r: (r[1] == 0, -r[1]))
    print("слот  id        последнее соединение   дней  МБ")
    for slot, hs, p in rows:
        seen = datetime.fromtimestamp(hs, timezone.utc) if hs else None
        days = (now - hs) // 86400 if hs else None
        print("%-5s %-9s %-21s %-5s %-6s" % (
            slot, names.get(str(slot), "-"),
            seen.strftime("%Y-%m-%d %H:%M") if seen else "никогда",
            "-" if days is None else days, p.get("traffic_mb") or 0))
    return 0


# ---------------------------------------------------------------- выдача профиля

def parse_ttl(value: str) -> int:
    m = re.fullmatch(r"(\d+)\s*([dhm])", (value or "").strip().lower())
    if not m:
        raise SystemExit("--ttl: ожидается формат 7d, 24h или 30m")
    return int(m.group(1)) * {"d": 86400, "h": 3600, "m": 60}[m.group(2)]


def make_code() -> str:
    return "".join(rnd.choice(CODE_ALPHABET) for _ in range(8))


def delivery_link(client_id: str, token: str) -> str:
    return "%s/p/%s/%s.zip" % (SITE, token, client_id)


def delivery_payload(reg: dict) -> dict:
    tokens, codes = {}, {}
    for c in reg["clients"]:
        d = c.get("delivery") or {}
        if c.get("status") == "revoked" or not d.get("token"):
            continue
        expires = int(d.get("expires_ts") or 0)
        tokens[d["token"]] = {"client": c["id"], "file": "%s.zip" % c["id"],
                              "expires": expires, "max": int(d.get("max_downloads") or 0)}
        if d.get("code") and not d.get("code_used_at"):
            codes[d["code"]] = {"token": d["token"], "expires": expires}
    return {"schema": 1, "updated_at": now_iso(), "tokens": tokens, "codes": codes}


def publish_delivery(reg: dict) -> None:
    write_json(DELIVERY_LOCAL, delivery_payload(reg))
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    ssh("cp -p %s %s.bak-%s 2>/dev/null || true"
        % (DELIVERY_REMOTE, DELIVERY_REMOTE, stamp))
    scp_up(DELIVERY_LOCAL, DELIVERY_REMOTE)
    ssh("chmod 600 %s" % DELIVERY_REMOTE)


def cmd_share(args) -> int:
    reg, _ = load(require_file=True)
    if args.list:
        rows = [c for c in reg["clients"] if (c.get("delivery") or {}).get("token")]
        if not rows:
            print("выданных ссылок нет")
            return 0
        print("слот  id        до                    скачано  код       статус")
        for c in sorted(rows, key=lambda x: x["slot"]):
            d = c["delivery"]
            left = int(d.get("expires_ts") or 0) - int(time.time())
            state = "истекла" if left <= 0 else (
                "код использован" if d.get("code_used_at") else "активна")
            print("%-5s %-9s %-21s %-8s %-9s %s" % (
                c["slot"], c["id"], d.get("expires_at") or "-",
                "%s/%s" % (d.get("downloads") or 0, d.get("max_downloads") or 0),
                d.get("code") if args.reveal else mask(d.get("code"), 2), state))
        return 0

    if not args.slot:
        print("укажите --slot N или --list")
        return 1
    c = find(reg, args.slot, active_only=True)
    if not c:
        print("слот %d: активного клиента нет" % args.slot)
        return 1
    apply = args.apply and not args.dry_run
    ttl = parse_ttl(args.ttl)
    expires_ts = int(time.time()) + ttl
    expires_at = datetime.fromtimestamp(expires_ts, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    print("%s: выдача профиля %s (слот %d)"
          % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)", c["id"], args.slot))
    print("  ссылка: %s/p/<token>/%s.zip (token 32 симв.)" % (SITE, c["id"]))
    print("  код:    8 символов, одноразовый, до %s" % expires_at)
    print("  лимит:  %d скачиваний" % args.downloads)
    print("  VPS:    %s/<token>/, %s" % (PRIVATE_ROOT, DELIVERY_REMOTE))
    if not apply:
        print("\n[dry-run] ничего не изменено; применение: --apply")
        return 0

    folder = CONFIGS / c["id"]
    prof = profile_of(c["id"])
    if not folder.is_dir() or prof is None:
        print("отказ: нет папки профиля %s" % folder)
        return 1
    zip_path = DIST / ("%s.zip" % c["id"])
    if not zip_path.is_file() or prof.stat().st_mtime > zip_path.stat().st_mtime:
        zip_path = zip_client(c["id"])
        print("  архив пересобран: %s" % zip_path.name)

    token = rnd.token_urlsafe(24)
    code = make_code()
    remote_dir = "%s/%s" % (PRIVATE_ROOT, token)
    ssh("mkdir -p %s && chown caddy:caddy %s && chmod 750 %s"
        % (remote_dir, remote_dir, remote_dir), check=True)
    scp_up(zip_path, remote_dir + "/")
    ssh("chown caddy:caddy %s/%s.zip && chmod 640 %s/%s.zip"
        % (remote_dir, c["id"], remote_dir, c["id"]), check=True)

    c["delivery"] = {
        "token": token,
        "code": code,
        "created_at": now_iso(),
        "expires_at": expires_at,
        "expires_ts": expires_ts,
        "max_downloads": args.downloads,
        "downloads": 0,
        "last_download_at": None,
        "code_used_at": None,
    }
    save(reg)
    publish_delivery(reg)
    print("\nготово:\n  ссылка: %s\n  код:    %s" % (delivery_link(c["id"], token), code))
    print("  отозвать: unshare --slot %d --apply" % args.slot)
    return 0


def cmd_unshare(args) -> int:
    reg, _ = load(require_file=True)
    c = find(reg, args.slot)
    if not c or not (c.get("delivery") or {}).get("token"):
        print("слот %d: выданной ссылки нет" % args.slot)
        return 0
    d = c["delivery"]
    apply = args.apply and not args.dry_run
    print("%s: погасить выдачу %s (слот %d)"
          % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)", c["id"], args.slot))
    print("  VPS: rm -rf %s/%s; ссылка и код -> 404" % (PRIVATE_ROOT, d["token"]))
    if not apply:
        print("\n[dry-run] ничего не изменено; применение: --apply")
        return 0
    ssh("rm -rf %s/%s" % (PRIVATE_ROOT, d["token"]))
    c.pop("delivery", None)
    save(reg)
    publish_delivery(reg)
    print("  выдача погашена")
    return 0


def issue_message(c: dict, link: str, code: str) -> str:
    name = c.get("name") or ""
    d = c.get("delivery") or {}
    expires = (d.get("expires_at") or "")[:10]
    secret = c.get("tg_secret") or ""
    tg = []
    if secret:
        ee = "ee" + secret + TLS_DOMAIN.encode("ascii").hex()
        for port in PORTS:
            tg.append("   port %d: tg://proxy?server=%s&port=%d&secret=%s"
                      % (port, WG_SERVER, port, ee))
    lines = [
        ("Привет, %s!" % name) if name else "Здравствуйте!",
        "",
        "Доступ к Киберкиту готов.",
        "",
        "1) Профиль (ваш личный ключ доступа):",
        "   " + link,
        "   Если ссылка не открывается, введите код %s на странице" % code,
        "   https://kiberkit.duckdns.org/get (код одноразовый, 24 часа).",
        "   Ссылка действует до %s, скачиваний: %s." % (expires, d.get("max_downloads") or 3),
        "",
        "2) Кит (программа, без установки):",
        "   https://kiberkit.duckdns.org/  -> «Скачать Киберкит»",
        "",
        "3) Установка (5 минут):",
        "   - распакуйте кит в папку без пробелов, например C:\\Kiberkit;",
        "   - положите clientN.zip прямо в папку \\configs (распаковывать не нужно);",
        "   - запустите Start.cmd, в UAC нажмите «Да»;",
        "   - дождитесь строки READY и проверьте 2ip.io (IP будет не ваш).",
    ]
    if tg:
        lines += [
            "",
            "4) Telegram без VPN (если пользуетесь):",
        ] + tg + [
            "   Включите «Автопереключение прокси» в настройках Telegram.",
        ]
    lines += [
        "",
        "Если что-то не работает — напишите мне и приложите start.log из папки кита.",
    ]
    return "\n".join(lines) + "\n"


def cmd_issue(args) -> int:
    reg, _ = load(require_file=True)
    problem = free_slot_valid(reg, args.slot)
    if problem and not args.force:
        print("отказ: %s" % problem)
        return 1
    apply = args.apply and not args.dry_run
    print("%s: выдача под ключ (слот %d, %s)"
          % ("ПРИМЕНЯЮ" if apply else "ПЛАН (dry-run)", args.slot, args.name))
    add_args = argparse.Namespace(
        slot=args.slot, name=args.name, contact=args.contact, template=None,
        force=args.force, skip_promote=True, apply=args.apply, dry_run=args.dry_run)
    rc = cmd_add(add_args)
    if rc != 0:
        return rc
    if not apply:
        print("\n  далее: share --slot %d --ttl %s --downloads %d (ссылка + код)"
              % (args.slot, args.ttl, args.downloads))
        print("  сообщение будет записано в artifacts\\issue\\")
        print("\n[dry-run] ничего не изменено; применение: --apply")
        return 0
    share_args = argparse.Namespace(
        list=False, slot=args.slot, ttl=args.ttl, downloads=args.downloads,
        reveal=False, apply=args.apply, dry_run=args.dry_run)
    rc = cmd_share(share_args)
    if rc != 0:
        return rc
    if not args.skip_sync:
        print("\n  MTProto: публикую USERS (sync)...")
        cmd_sync(argparse.Namespace(apply=True, dry_run=False, prune=False))
    reg, _ = load(require_file=True)
    c = find(reg, args.slot, active_only=True)
    if not c:
        print("  ! клиент не найден после add")
        return 1
    d = c.get("delivery") or {}
    text = issue_message(c, delivery_link(c["id"], d.get("token") or ""), d.get("code") or "")
    out_dir = ROOT / "artifacts" / "issue"
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
    path = out_dir / ("%s-%s.txt" % (c["id"], stamp))
    path.write_text(text, encoding="utf-8", newline="\n")
    print("\n--- сообщение клиенту ---\n")
    print(text)
    print("сохранено: %s" % path)
    if args.skip_sync:
        print("! --skip-sync: USERS MTProto не публиковались, TG-ссылки неактивны до sync")
    return 0


# ---------------------------------------------------------------- CLI
def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        prog="clients.py",
        description="реестр клиентов кита: list/add/show/revoke/rotate/export/share/unshare/issue/sync/stats/monitor")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def base(name: str, help_text: str) -> argparse.ArgumentParser:
        sp = sub.add_parser(name, help=help_text)
        sp.add_argument("--dry-run", action="store_true", help="только план (по умолчанию)")
        sp.add_argument("--apply", action="store_true", help="выполнить изменения")
        return sp

    base("import", "собрать реестр из kiberkit\\configs + artifacts + SECRETS.local.md")

    sp = base("list", "таблица клиентов")
    sp.add_argument("--all", action="store_true", help="включая отозванных")
    sp.add_argument("--by-seen", action="store_true", help="сортировка: давно не выходил первым")

    sp = base("add", "новый клиент на свободном слоте")
    sp.add_argument("--slot", type=int, required=True)
    sp.add_argument("--name", required=True)
    sp.add_argument("--contact", default="")
    sp.add_argument("--template", type=int, help="слот-шаблон профиля (по умолчанию старший)")
    sp.add_argument("--force", action="store_true", help="перезалить занятый слот")
    sp.add_argument("--skip-promote", action="store_true", help="не пересобирать раздачу")

    sp = base("show", "карточка клиента")
    sp.add_argument("--slot", type=int, required=True)
    sp.add_argument("--reveal", action="store_true", help="показать секреты полностью")

    sp = base("revoke", "отозвать доступ")
    sp.add_argument("--slot", type=int, required=True)
    sp.add_argument("--verify", action="store_true", help="проверить 401 на /api/report")
    sp.add_argument("--keep-files", action="store_true", help="не убирать папку конфига")
    sp.add_argument("--skip-promote", action="store_true")

    sp = base("unbind", "снять аренду профиля (перенос на другой ПК)")
    sp.add_argument("--slot", type=int, required=True)

    sp = base("rotate", "перевыпустить токен или MTProto-секрет")
    sp.add_argument("--slot", type=int, required=True)
    sp.add_argument("--token", action="store_true")
    sp.add_argument("--tg", action="store_true")
    sp.add_argument("--verify", action="store_true", help="проверить старый/новый токен на API")
    sp.add_argument("--skip-promote", action="store_true")

    sp = base("export", "архивы clientN.zip + CLIENTS.md")
    sp.add_argument("--slot", type=int)

    sp = base("share", "выдать профиль: персональная ссылка + одноразовый код")
    sp.add_argument("--slot", type=int)
    sp.add_argument("--ttl", default="7d", help="срок: 7d, 24h, 30m")
    sp.add_argument("--downloads", type=int, default=3, help="лимит скачиваний")
    sp.add_argument("--list", action="store_true", help="список выданных ссылок")
    sp.add_argument("--reveal", action="store_true", help="коды в --list без маски")

    sp = base("unshare", "погасить ссылку и код профиля")
    sp.add_argument("--slot", type=int, required=True)

    sp = base("issue", "выдача под ключ: клиент + профиль + ссылка/код + сообщение")
    sp.add_argument("--slot", type=int, required=True)
    sp.add_argument("--name", required=True)
    sp.add_argument("--contact", default="")
    sp.add_argument("--ttl", default="7d")
    sp.add_argument("--downloads", type=int, default=3)
    sp.add_argument("--force", action="store_true")
    sp.add_argument("--skip-sync", action="store_true",
                    help="не публиковать USERS MTProto (Telegram-ссылки пока не заработают)")

    sp = base("sync", "привести VPS к реестру: WG-пиры, токены, USERS MTProto")
    sp.add_argument("--prune", action="store_true",
                    help="удалить на VPS пиры, которых нет в реестре")

    base("stats", "учёт: awg dump + отчёты -> last_seen, трафик, версия кита")
    base("monitor", "активность профилей по серверному WG-монитору")
    return ap


def main(argv: list[str]) -> int:
    args = build_parser().parse_args(argv)
    handlers = {
        "import": cmd_import,
        "list": cmd_list,
        "add": cmd_add,
        "show": cmd_show,
        "revoke": cmd_revoke,
        "unbind": cmd_unbind,
        "rotate": cmd_rotate,
        "export": cmd_export,
        "share": cmd_share,
        "unshare": cmd_unshare,
        "issue": cmd_issue,
        "sync": cmd_sync,
        "stats": cmd_stats,
        "monitor": cmd_monitor,
    }
    return handlers[args.cmd](args)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
