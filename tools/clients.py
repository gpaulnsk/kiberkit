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

Меняющие команды по умолчанию работают как --dry-run; применение: --apply.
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
ADD_SCRIPT = "/opt/add_wg_client_nopsk.sh"
PEER_CMD = "docker exec amnezia-wg awg show wg0"

PORTS = [2443, 2053, 10443]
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
    save(reg)
    write_artifacts(reg)
    upload_tokens(reg)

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


# ---------------------------------------------------------------- CLI

def build_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(
        prog="clients.py",
        description="реестр клиентов кита: list/add/show/revoke/rotate/export")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def base(name: str, help_text: str) -> argparse.ArgumentParser:
        sp = sub.add_parser(name, help=help_text)
        sp.add_argument("--dry-run", action="store_true", help="только план (по умолчанию)")
        sp.add_argument("--apply", action="store_true", help="выполнить изменения")
        return sp

    base("import", "собрать реестр из kiberkit\\configs + artifacts + SECRETS.local.md")

    sp = base("list", "таблица клиентов")
    sp.add_argument("--all", action="store_true", help="включая отозванных")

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

    sp = base("rotate", "перевыпустить токен или MTProto-секрет")
    sp.add_argument("--slot", type=int, required=True)
    sp.add_argument("--token", action="store_true")
    sp.add_argument("--tg", action="store_true")
    sp.add_argument("--verify", action="store_true", help="проверить старый/новый токен на API")
    sp.add_argument("--skip-promote", action="store_true")

    sp = base("export", "архивы clientN.zip + CLIENTS.md")
    sp.add_argument("--slot", type=int)
    return ap


def main(argv: list[str]) -> int:
    args = build_parser().parse_args(argv)
    handlers = {
        "import": cmd_import,
        "list": cmd_list,
        "add": cmd_add,
        "show": cmd_show,
        "revoke": cmd_revoke,
        "rotate": cmd_rotate,
        "export": cmd_export,
    }
    return handlers[args.cmd](args)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
