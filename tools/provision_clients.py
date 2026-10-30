#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Provision the Kiberportal kit up to 20 clients on both protocols.

  WireGuard (AmneziaWG): slots 3..22  -> kiberkit/configs/clientN
  Xray VLESS+REALITY   : clients 1..20 -> client-configs/clientN.yaml

Idempotent: re-running only fills in what is missing. Private keys are never
printed: they go straight into the client profile and SECRETS.local.md.

Usage:  python tools/provision_clients.py
        python tools/provision_clients.py --verify-only
"""
from __future__ import annotations

import argparse
import base64
import io
import json
import re
import shutil
import subprocess
import sys
import tarfile
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
KIT_CONFIGS = ROOT / "kiberkit" / "configs"
TEMPLATE = KIT_CONFIGS / "client11"
SECRETS = ROOT / "SECRETS.local.md"
XRAY_LOCAL = ROOT / "client-configs"
STATE = ROOT / "tools" / ".clients_state.json"
HOST = "root@46.226.165.226"

WG_FIRST, WG_LAST = 3, 22
XRAY_FIRST, XRAY_LAST = 1, 20

TEMPLATE_IP = "ip: 10.8.2.11/24"
TEMPLATE_PRIV = "WFCwf/dNBiCyjW+AMVor7az0pWRSwbebsxMs57uB9Vs="
SERVER_PUB = "ssT6B3ZUF1AYvwlo/9aw3IAVMYAmx80s34vkUZw1/Ac="

XRAY_REALITY_PUB = "IlzOlEW93ShLrFWbFxJ7gyABr-Nd3-CYw-Xwj52KHVw"
XRAY_SHORT_ID = "b7d98f679867c458"
XRAY_TEMPLATE = XRAY_LOCAL / "client10.yaml"
XRAY_TEMPLATE_UUID = "422c75ec-f694-49e2-9887-963af739fab1"


def log(msg: str) -> None:
    print(msg, flush=True)


def run(cmd: str, data: bytes | None = None, timeout: int = 180) -> str:
    """Run a command on the VPS and return stdout (UTF-8). Never echoes stdout
    on failure, because it may contain private keys."""
    p = subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", HOST, cmd],
        input=data,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
    )
    if p.returncode != 0:
        err = p.stderr.decode("utf-8", "replace").strip()[:400]
        raise RuntimeError(f"ssh command failed (rc={p.returncode}): {cmd[:90]} :: {err}")
    return p.stdout.decode("utf-8", "replace")


def upload(remote_path: str, content: bytes) -> None:
    """Write bytes to a remote file without shell-quoting problems."""
    b64 = base64.b64encode(content).decode("ascii")
    run(f"printf %s '{b64}' | base64 -d > {remote_path}")


def load_state() -> dict:
    if STATE.exists():
        return json.loads(STATE.read_text("utf-8"))
    return {}


def save_state(state: dict) -> None:
    STATE.write_text(json.dumps(state, indent=2, sort_keys=True), "utf-8")


def pubkey(priv: str) -> str:
    out = run("docker exec -i amnezia-wg awg pubkey", (priv + "\n").encode())
    return out.strip()


def parse_peers(conf: str) -> dict[int, str]:
    """Return {slot: public_key} from wg0.conf."""
    peers: dict[int, str] = {}
    cur = None
    for raw in conf.splitlines():
        line = raw.strip()
        if line.startswith("PublicKey") and "=" in line:
            cur = line.split("=", 1)[1].strip()
        elif line.startswith("AllowedIPs") and cur:
            m = re.search(r"10\.8\.2\.(\d+)/32", line)
            if m:
                peers[int(m.group(1))] = cur
    return peers


def read_profile_priv(folder: Path) -> str:
    prof = next((folder / "profiles").glob("*.yaml"))
    text = prof.read_text("utf-8")
    m = re.search(r"^\s{2}private-key: (\S+)$", text, re.M)
    if not m:
        raise RuntimeError(f"no private-key in {prof}")
    return m.group(1)


def read_slot12_priv() -> str:
    text = SECRETS.read_text("utf-8")
    m = re.search(r"##\s*Слот 12.*?priv `([^`]+)`", text, re.S)
    if not m:
        raise RuntimeError("slot 12 private key not found in SECRETS.local.md")
    return m.group(1)


def create_client_folder(slot: int, priv: str) -> Path:
    dst = KIT_CONFIGS / f"client{slot}"
    if dst.exists():
        return dst
    if not TEMPLATE.exists():
        raise RuntimeError(f"template folder missing: {TEMPLATE}")
    shutil.copytree(TEMPLATE, dst)
    prof = next((dst / "profiles").glob("*.yaml"))
    text = prof.read_text("utf-8")
    if TEMPLATE_IP not in text:
        raise RuntimeError(f"template ip not found in {prof}")
    if TEMPLATE_PRIV not in text:
        raise RuntimeError(f"template private-key not found in {prof}")
    text = text.replace(TEMPLATE_IP, f"ip: 10.8.2.{slot}/24", 1)
    lines = text.splitlines(keepends=True)
    done = False
    for i, line in enumerate(lines):
        if line.strip() == f"private-key: {TEMPLATE_PRIV}":
            lines[i] = line.replace(TEMPLATE_PRIV, priv, 1)
            done = True
            break
    if not done:
        raise RuntimeError(f"private-key line not replaced in {prof}")
    prof.write_text("".join(lines), "utf-8", newline="")
    return dst


def ensure_wireguard(state: dict, verify_only: bool) -> dict[int, str]:
    log("== WireGuard: slots 3..22 ==")
    conf = run("cat /opt/amnezia/wg0.conf")
    peers = parse_peers(conf)
    log(f"   server peers now: {len(peers)} (slots {sorted(peers)})")
    if not verify_only:
        run("cp -a /opt/amnezia/wg0.conf /opt/amnezia/wg0.conf.bak-$(date +%Y%m%d-%H%M%S)")

    for slot in range(WG_FIRST, WG_LAST + 1):
        folder = KIT_CONFIGS / f"client{slot}"
        key = str(slot)

        if folder.exists():
            priv = read_profile_priv(folder)
            state.setdefault(key, {})["priv"] = priv
            state[key].setdefault("pub", peers.get(slot, ""))
            save_state(state)
            log(f"   slot {slot:>2}: config exists")
            continue

        if verify_only:
            log(f"   slot {slot:>2}: MISSING config (verify-only)")
            continue

        if slot == 12 and not state.get(key, {}).get("priv"):
            state.setdefault(key, {})["priv"] = read_slot12_priv()
            state[key]["pub"] = peers.get(slot, "")
            save_state(state)

        if slot in peers:
            if key in state and state[key].get("priv"):
                priv = state[key]["priv"]
            else:
                raise RuntimeError(
                    f"slot {slot} exists on server but no local private key is known; "
                    "revoke the peer and re-run"
                )
        else:
            out = run(f"sh /opt/add_wg_client.sh {slot}")
            m_pub = re.search(r"client pub: (\S+)", out)
            m_priv = re.search(r"private-key: (\S+)", out)
            if not m_pub or not m_priv:
                raise RuntimeError(f"unexpected add_wg_client.sh output for slot {slot}")
            priv = m_priv.group(1)
            peers[slot] = m_pub.group(1)
            # keep the key before touching the filesystem
            state.setdefault(key, {})["priv"] = priv
            state[key]["pub"] = peers.get(slot, "")
            save_state(state)

        create_client_folder(slot, priv)
        # verify that the private key matches the server peer
        if slot in peers:
            got = pubkey(priv)
            if got != peers[slot]:
                raise RuntimeError(f"key mismatch for slot {slot}")
        state[key]["pub"] = peers.get(slot, "")
        save_state(state)
        log(f"   slot {slot:>2}: created")

    return peers


def xray_known(clients_txt: str) -> dict[int, str]:
    known: dict[int, str] = {}
    for line in clients_txt.splitlines():
        m = re.match(r"\s*(\d+)\s+([0-9a-fA-F-]{36})\s*$", line)
        if m:
            known[int(m.group(1))] = m.group(2)
    return known


def render_xray_client(n: int, uid: str) -> str:
    text = XRAY_TEMPLATE.read_text("utf-8")
    text = re.sub(
        r"^# Xray VLESS\+REALITY client \d+ \(of \d+\)$",
        f"# Xray VLESS+REALITY client {n} (of {XRAY_LAST})",
        text,
        count=1,
        flags=re.M,
    )
    text = text.replace("Xray_REALITY_10", f"Xray_REALITY_{n}")
    text = text.replace(XRAY_TEMPLATE_UUID, uid)
    if uid not in text:
        raise RuntimeError("xray template uuid replacement failed")
    return text


def ensure_xray() -> dict[int, str]:
    log("== Xray: clients 1..20 ==")
    conf_text = run("cat /opt/xray-reality/config.json")
    clients_txt = run("cat /opt/xray-reality/clients.txt")
    conf = json.loads(conf_text)
    known = xray_known(clients_txt)

    cfg_by_num: dict[int, str] = {}
    for c in conf["inbounds"][0]["settings"]["clients"]:
        m = re.match(r"client(\d+)$", c.get("email", ""))
        if m:
            cfg_by_num[int(m.group(1))] = c["id"]

    # keep the ids that the running server already has
    for n, uid in cfg_by_num.items():
        if n not in known:
            known[n] = uid

    generated = 0
    for n in range(XRAY_FIRST, XRAY_LAST + 1):
        if n not in known:
            known[n] = str(uuid.uuid4())
            generated += 1
    log(f"   existing ids: {len(cfg_by_num)}, generated now: {generated}")

    desired = [
        {"id": known[n], "flow": "xtls-rprx-vision", "email": f"client{n}"}
        for n in range(XRAY_FIRST, XRAY_LAST + 1)
    ]
    desired_txt = "".join(f"{n} {known[n]}\n" for n in range(XRAY_FIRST, XRAY_LAST + 1))

    changed = desired != conf["inbounds"][0]["settings"]["clients"] or desired_txt != clients_txt
    if changed:
        conf["inbounds"][0]["settings"]["clients"] = desired
        new_conf = (json.dumps(conf, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
        run("cp -a /opt/xray-reality/config.json /opt/xray-reality/config.json.bak-$(date +%Y%m%d-%H%M%S)")
        run("cp -a /opt/xray-reality/clients.txt /opt/xray-reality/clients.txt.bak-$(date +%Y%m%d-%H%M%S)")
        upload("/opt/xray-reality/config.json", new_conf)
        upload("/opt/xray-reality/clients.txt", desired_txt.encode("utf-8"))
        run("docker exec xray-reality xray -test -c /etc/xray/config.json", timeout=60)
        log("   config written, xray -test: OK")
        run("docker restart xray-reality", timeout=90)
        time.sleep(3)
    else:
        log("   server already has 20 clients")

    status = run("docker ps --filter name=xray-reality --format '{{.Status}}'").strip()
    listen = run("ss -tlnp | grep ':8443' || true").strip()
    if "Up" not in status or ":8443" not in listen:
        raise RuntimeError(f"xray did not come up: status={status!r} listen={listen!r}")
    log(f"   container: {status}; port 8443: listening")

    files: dict[str, bytes] = {}
    for n in range(XRAY_FIRST, XRAY_LAST + 1):
        text = render_xray_client(n, known[n])
        (XRAY_LOCAL / f"client{n}.yaml").write_text(text, "utf-8", newline="")
        files[f"client{n}.yaml"] = text.encode("utf-8")

    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        for name, data in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            info.mode = 0o644
            tf.addfile(info, io.BytesIO(data))
    run("mkdir -p /opt/xray-reality/clients")
    upload("/tmp/kiber-xray-clients.tar.gz", buf.getvalue())
    run("tar -xzf /tmp/kiber-xray-clients.tar.gz -C /opt/xray-reality/clients && rm -f /tmp/kiber-xray-clients.tar.gz")
    log(f"   local + server configs written: {len(files)}")
    return known


def write_secrets(state: dict, peers: dict[int, str]) -> None:
    text = SECRETS.read_text("utf-8")
    cut = re.search(r"\n##\s*Слот", text)
    if cut:
        text = text[: cut.start()].rstrip() + "\n"
    lines = [
        "",
        "## Слоты 12-22 (20 клиентов, 31.10.2026) - БЕЗ preshared key",
        "",
        "| Слот | IP | Private key | Public key |",
        "|------|----|-------------|------------|",
    ]
    for n in range(12, WG_LAST + 1):
        st = state.get(str(n), {})
        priv = st.get("priv", "")
        pub = st.get("pub") or peers.get(n, "")
        if priv:
            lines.append(f"| {n} | 10.8.2.{n} | `{priv}` | `{pub}` |")
    SECRETS.write_text(text + "\n".join(lines) + "\n", "utf-8", newline="")
    log(f"   SECRETS.local.md: slots 12..{WG_LAST} recorded")


def verify(peers: dict[int, str]) -> bool:
    log("== verify ==")
    ok = True

    conf = run("cat /opt/amnezia/wg0.conf")
    live = parse_peers(conf)
    missing = [n for n in range(WG_FIRST, WG_LAST + 1) if n not in live]
    log(f"   WG peers on server: {len(live)}; missing slots: {missing or 'none'}")
    ok &= not missing

    if missing:
        return False

    dump = run("docker exec amnezia-wg awg show wg0 dump")
    psk_bad = []
    for line in dump.splitlines()[1:]:
        parts = line.split("\t")
        if len(parts) > 3 and parts[1] not in ("(none)", "(hidden)"):
            psk_bad.append(parts[3])
    log(f"   peers with PSK: {len(psk_bad)} (must be 0)")
    ok &= not psk_bad

    # private key -> public key must match the peer for every slot
    mapping = {}
    for n in range(WG_FIRST, WG_LAST + 1):
        folder = KIT_CONFIGS / f"client{n}"
        if not folder.exists():
            log(f"   slot {n:>2}: NO CONFIG")
            ok = False
            continue
        priv = read_profile_priv(folder)
        text = next((folder / "profiles").glob("*.yaml")).read_text("utf-8")
        if f"ip: 10.8.2.{n}/24" not in text:
            log(f"   slot {n:>2}: wrong ip in profile")
            ok = False
        mapping[n] = priv

    payload = "".join(f"{n} {p}\n" for n, p in mapping.items()).encode()
    script = (
        'while read n k; do '
        'p=$(printf "%s" "$k" | docker exec -i amnezia-wg awg pubkey); '
        'echo "$n $p"; done'
    )
    out = run(script, payload)
    derived = {}
    for line in out.splitlines():
        m = re.match(r"(\d+)\s+(\S+)", line)
        if m:
            derived[int(m.group(1))] = m.group(2)
    mismatched = [n for n in mapping if derived.get(n) != live[n]]
    log(f"   key pairs verified: {len(derived)}/{len(mapping)}; mismatched: {mismatched or 'none'}")
    ok &= not mismatched

    local_n = len(list(XRAY_LOCAL.glob("client*.yaml")))
    log(f"   Xray local configs: {local_n} (expected {XRAY_LAST})")
    ok &= local_n == XRAY_LAST

    log("RESULT: " + ("PASS" if ok else "FAIL"))
    return ok


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify-only", action="store_true")
    args = ap.parse_args()

    state = load_state()

    if args.verify_only:
        peers = parse_peers(run("cat /opt/amnezia/wg0.conf"))
        return 0 if verify(peers) else 1

    peers = ensure_wireguard(state, verify_only=False)
    known = ensure_xray()
    write_secrets(state, peers)
    ok = verify(peers)

    log("")
    log(f"WG slots ready : {WG_FIRST}..{WG_LAST} ({WG_LAST - WG_FIRST + 1} clients)")
    log(f"Xray clients   : {XRAY_FIRST}..{XRAY_LAST} ({XRAY_LAST - XRAY_FIRST + 1} clients)")
    log(f"Server public  : {SERVER_PUB}  xray reality pub: {XRAY_REALITY_PUB} sid={XRAY_SHORT_ID}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
