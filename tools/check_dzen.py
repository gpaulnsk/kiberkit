#!/usr/bin/env python3
"""check_dzen.py - test every Dzen host on three routes: DIRECT, kit proxy, VPS.

Routes:
  direct - plain curl from this host (ISP path)
  kit    - curl -x http://127.0.0.1:7890 (KiberportalX rules)
  vps    - same request executed on the VPS over ssh

Output: one table line per host. Values are HTTP codes, "TLS" when the TLS
handshake fails (SNI blocking), "ERR" for other transport errors.
ASCII source; UTF-8 output.
"""

from __future__ import annotations

import concurrent.futures
import io
import subprocess
import sys

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

SSH = ["ssh", "-o", "ConnectTimeout=15", "root@46.226.165.226"]
IMAGE = (
    "https://avatars.dzeninfra.ru/get-zen_doc/271828/pub_6ae149568872795b73bb2559_"
    "6ae149562099590fb157b5a0/lazy_smart_crop_1280x720"
)
IMG_HOST = IMAGE.replace("avatars.dzeninfra.ru", "img.dzeninfra.ru")

TARGETS = [
    ("dzen.ru", "https://dzen.ru/"),
    ("www.dzen.ru", "https://www.dzen.ru/"),
    ("zen.yandex.ru", "https://zen.yandex.ru/"),
    ("dzen.yandex.ru", "https://dzen.yandex.ru/"),
    ("sso.dzen.ru", "https://sso.dzen.ru/"),
    ("suggest.sso.dzen.ru", "https://suggest.sso.dzen.ru/"),
    ("stats.dzen.ru", "https://stats.dzen.ru/"),
    ("rum.dzen.ru", "https://rum.dzen.ru/"),
    ("avatars.dzeninfra.ru", IMAGE),
    ("img.dzeninfra.ru", IMG_HOST),
    ("static.dzeninfra.ru", "https://static.dzeninfra.ru/"),
    ("dzeninfra.ru", "https://dzeninfra.ru/"),
    ("avatars.mds.yandex.net", "https://avatars.mds.yandex.net/"),
    ("mdd.yandex.net", "https://mdd.yandex.net/"),
    ("favicon.yandex.net", "https://favicon.yandex.net/"),
    ("static-mon.yandex.net", "https://static-mon.yandex.net/"),
    ("yastatic.net", "https://yastatic.net/"),
    ("yandex.ru", "https://yandex.ru/"),
    ("passport.yandex.ru", "https://passport.yandex.ru/"),
    ("an.yandex.ru", "https://an.yandex.ru/"),
    ("mc.yandex.ru", "https://mc.yandex.ru/"),
    ("top-fwz1.mail.ru", "https://top-fwz1.mail.ru/"),
    ("privacy-cs.mail.ru", "https://privacy-cs.mail.ru/"),
    ("sdk-api.apptracer.ru", "https://sdk-api.apptracer.ru/"),
]


def code(out: str, err: str) -> str:
    if "schannel" in err or "SSL" in err or "handshake" in err:
        return "TLS"
    if "Could not resolve" in err or "resolve host" in err:
        return "DNS"
    if "timed out" in err or "Timeout" in err:
        return "TO"
    val = out.strip().split()[-1] if out.strip() else ""
    return val if val.isdigit() and val != "000" else "ERR"


def curl(url: str, proxy: str | None = None) -> str:
    cmd = ["curl.exe", "-sS", "-L", "-m", "12", "-o", os_devnull(), "-w", "%{http_code}"]
    if proxy:
        cmd += ["-x", proxy]
    cmd.append(url)
    p = subprocess.run(cmd, capture_output=True, text=True, errors="replace")
    return code(p.stdout, p.stderr)


def os_devnull() -> str:
    return "NUL"


def vps_codes(urls: list[str]) -> dict[str, str]:
    script = "\n".join(
        'printf "%s " %s; curl -sS -L -m 12 -o /dev/null -w "%%{http_code}\\n" %s 2>/dev/null || echo ERR'
        % (sh_quote(u), sh_quote(u), sh_quote(u))
        for u in urls
    )
    p = subprocess.run(SSH + ["sh -s"], input=script, capture_output=True, text=True, errors="replace")
    res = {}
    for line in p.stdout.splitlines():
        parts = line.rsplit(" ", 1)
        if len(parts) == 2:
            res[parts[0]] = parts[1].strip()
    return res


def sh_quote(s: str) -> str:
    return "'" + s.replace("'", "'\\''") + "'"


def main() -> int:
    urls = [u for _, u in TARGETS]
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        direct = dict(zip(urls, ex.map(lambda u: curl(u), urls)))
        kit = dict(zip(urls, ex.map(lambda u: curl(u, "http://127.0.0.1:7890"), urls)))
    vps = vps_codes(urls)

    print("%-24s %-6s %-6s %-6s %s" % ("host", "direct", "kit", "vps", "verdict"))
    bad = 0
    for name, url in TARGETS:
        d, k, v = direct.get(url, "?"), kit.get(url, "?"), vps.get(url, "?")
        ok = [x for x in (d, k, v) if x.isdigit() and 200 <= int(x) < 400]
        verdict = "ok" if len(ok) == 3 else ("partial(%d/3)" % len(ok))
        if len(ok) < 3:
            bad += 1
        print("%-24s %-6s %-6s %-6s %s" % (name, d, k, v, verdict))
    print("hosts with issues: %d/%d" % (bad, len(TARGETS)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
