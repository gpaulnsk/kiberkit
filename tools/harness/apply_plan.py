#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""apply_plan.py - fill plan.json for the rutracker.org task (contract v3).

1. checks plan.json exists and its profile is docs/ai/harness/profiles/cli.json;
2. writes details/s1.md .. details/s6.md (Что сейчас / Что сделать / Проверка / Риски и границы;
   первая строка Проверки начинается с "shell " или "node ");
3. adds steps s1..s6 through plan.mjs add via subprocess.run(list, shell=False).
Stops at the first failure and prints the failing command.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

ROOT = Path(__file__).resolve().parents[2]
PLAN = ROOT / "docs" / "ai" / "harness" / "plans" / "rutracker-vps" / "plan.json"
DETAILS = PLAN.parent / "details"
ARTIFACTS = ROOT / "artifacts"
PLAN_MJS = Path(r"C:\Users\Paul2\.config\opencode\scripts\plan.mjs")
EXPECTED_PROFILE_SUFFIX = "docs/ai/harness/profiles/cli.json"

SSH_CHECK = ('ssh -T root@46.226.165.226 "curl -sS -m 20 -o /dev/null '
             "-w '%{http_code}' https://rutracker.org/forum/index.php\"")

STEPS = [
    {
        "id": "s1",
        "title": "Проверить rutracker.org с VPS",
        "summary": "Измерить, отдаёт ли VPS (Helsinki, FI) HTTP 200 на форум rutracker.org; "
                   "от этого зависит нанесение правила",
        "acceptance": "С VPS получен HTTP 200 на https://rutracker.org/forum/index.php",
        "validation": SSH_CHECK,
        "artifact": "artifacts/s1-vps-curl.log",
        "depends_on": None,
        "detail": {
            "now": "С домашнего маршрута rutracker.org отдаёт 502 (Cloudflare). Внешний фетчер вне РФ "
                   "получил полный форум, то есть сайт жив. Доступ с VPS (Helsinki, FI) не измерялся.",
            "todo": "Один HTTPS-запрос с VPS. Конфиги не меняются.",
            "check": "shell " + SSH_CHECK,
            "risks": "Cloudflare может отдать 403/капчу с финского IP — тогда правило не наносим, "
                     "фиксируем факт. Анонсы трекера (UDP/TCP) не проверяются: правило их не покрывает.",
        },
    },
    {
        "id": "s2",
        "title": "Патчер add_rutracker.py и нанесение правила",
        "summary": "Правило DOMAIN-SUFFIX,rutracker.org,ChatGPT-Швеция выше HODCA/MATCH в 20 kit-профилях, "
                   "Kiber-amnezia-06.yaml и установленном профиле, с бэкапом",
        "acceptance": "22 файла изменены, в каждом ровно одна строка правила, YAML валиден",
        "validation": "shell python tools/add_rutracker.py --dry-run; python tools/add_rutracker.py",
        "artifact": "artifacts/s2-patch-diff.txt",
        "depends_on": "s1",
        "detail": {
            "now": "В 20 kit-профилях, Kiber-amnezia-06.yaml и установленном профиле правила для "
                   "rutracker.org нет.",
            "todo": "Написать tools/add_rutracker.py по образцу tools/add_dzen.py: идемпотентно, бэкап в "
                   "settings-backup-3110/rutracker-pre-patch/, строка "
                   "'  - DOMAIN-SUFFIX,rutracker.org,ChatGPT-Швеция' вставляется после правил OpenCode/Dzen "
                   "(выше HODCA/RULE-SET/MATCH). Затем прогнать без --dry-run.",
            "check": "shell python tools/add_rutracker.py --dry-run",
            "risks": "Правило доменное: только HTTP(S) rutracker.org, не анонсы и не поддомены. "
                     "Вставка ниже MATCH делает правило мёртвым — проверяется в s3.",
        },
    },
    {
        "id": "s3",
        "title": "Приёмка конфигов",
        "summary": "Проверить комплект и приоритет правила в rules",
        "acceptance": "verify_kit.py = PASS 20/20; правило стоит в первых строках rules у всех 20 профилей",
        "validation": "shell python tools/verify_kit.py",
        "artifact": "artifacts/s3-verify-kit.log",
        "depends_on": "s2",
        "detail": {
            "now": "Патч нанесён (s2), автоматической приёмки не было.",
            "todo": "Прогнать verify_kit.py и выборочно показать первые правила двух профилей.",
            "check": "shell python tools/verify_kit.py",
            "risks": "verify_kit.py проверяет структуру и уникальность, но не маршрут: "
                     "маршрут подтверждается в s5.",
        },
    },
    {
        "id": "s4",
        "title": "Пересборка раздачи",
        "summary": "Пересобрать dist/client-updates, dist/zips и контрольные суммы с новым правилом",
        "acceptance": "20 zip, checksums обновлены, в client3.zip присутствует правило rutracker.org",
        "validation": "shell powershell -NoProfile -ExecutionPolicy Bypass -File tools/package_client_updates.ps1",
        "artifact": "artifacts/s4-package.log",
        "depends_on": "s3",
        "detail": {
            "now": "dist/client-updates и dist/zips собраны до появления правила.",
            "todo": "Пересобрать папки, архивы и контрольные суммы.",
            "check": "shell powershell -NoProfile -ExecutionPolicy Bypass -File tools/package_client_updates.ps1",
            "risks": "dist в gitignore (приватные ключи) — в репозиторий не попадает, раздача только вручную.",
        },
    },
    {
        "id": "s5",
        "title": "UAC-рестарт ядра и проверка маршрута",
        "summary": "Применить профиль в живом ядре (UAC подтверждает человек) и проверить "
                   "rutracker/Dzen/OpenCode через 127.0.0.1:7890",
        "acceptance": "rutracker.org = 200 через 127.0.0.1:7890; dzen.ru = 200; opencode.ai = 200",
        "validation": "shell curl.exe -x http://127.0.0.1:7890 -sS -m 20 -o NUL "
                      "-w '%{http_code}' https://rutracker.org/forum/index.php",
        "artifact": "artifacts/s5-proxy-checks.log",
        "depends_on": "s4",
        "detail": {
            "now": "Ядро работает с прежним профилем; правило применится только после рестарта службы и GUI.",
            "todo": "ЧЕЛОВЕК: подтвердить UAC при рестарте KiberportalXHelperService и запуске GUI. "
                   "После этого проверить три URL через прокси кита.",
            "check": "shell curl.exe -x http://127.0.0.1:7890 -sS -m 20 -o NUL "
                     "-w '%{http_code}' https://rutracker.org/forum/index.php",
            "risks": "Сессия OpenCode может оборваться — возврат через OpenCode-Kiberkit.bat. "
                     "Без UAC-шага правило в живом ядре не действует.",
        },
    },
    {
        "id": "s6",
        "title": "Документация и git",
        "summary": "Обновить PROGRESS.md и CLIENT-UPDATE.md, закоммитить и запушить в hub",
        "acceptance": "Коммит feat(routing): rutracker.org via VPS; hub kiberportal/main указывает на него",
        "validation": "shell git log --oneline -1",
        "artifact": "artifacts/s6-git.log",
        "depends_on": "s5",
        "detail": {
            "now": "Изменения не зафиксированы, PROGRESS.md и CLIENT-UPDATE.md не обновлены.",
            "todo": "Дописать раздел в PROGRESS.md и пункт «Что нового» в CLIENT-UPDATE.md, "
                   "закоммитить, запушить в hub kiberportal/main.",
            "check": "shell git log --oneline -1",
            "risks": "Пуш только в локальный hub. Приватные ключи и dist не коммитятся.",
        },
    },
]


def fail(msg: str, cmd: list[str] | None = None) -> None:
    print("FAILED: " + msg)
    if cmd:
        print("command: " + " ".join(cmd))
    raise SystemExit(1)


def normalize(path: str) -> str:
    return str(path).replace("\\", "/").rstrip("/")


def load_plan() -> dict:
    if not PLAN.is_file():
        fail("plan.json not found: %s" % PLAN)
    try:
        data = json.loads(PLAN.read_text(encoding="utf-8"))
    except Exception as exc:
        fail("plan.json is not valid JSON: %s" % exc)

    profile = normalize(data.get("profile", ""))
    if not profile.endswith(EXPECTED_PROFILE_SUFFIX):
        fail("plan profile is %r, expected .../%s" % (profile, EXPECTED_PROFILE_SUFFIX))

    return data


def write_details() -> None:
    DETAILS.mkdir(parents=True, exist_ok=True)
    for step in STEPS:
        d = step["detail"]
        text = ("## Что сейчас\n%s\n\n"
                "## Что сделать\n%s\n\n"
                "## Проверка\n%s\n\n"
                "## Риски и границы\n%s\n" % (d["now"], d["todo"], d["check"], d["risks"]))
        path = DETAILS / ("%s.md" % step["id"])
        path.write_text(text, encoding="utf-8", newline="\n")
        print("details: %s" % path)


def add_steps() -> None:
    if not PLAN_MJS.is_file():
        fail("plan.mjs not found: %s" % PLAN_MJS)
    ARTIFACTS.mkdir(parents=True, exist_ok=True)

    for step in STEPS:
        cmd = ["node", str(PLAN_MJS), "add",
               "--id", step["id"],
               "--title", step["title"],
               "--summary", step["summary"],
               "--acceptance", step["acceptance"],
               "--validation", step["validation"],
               "--artifact", step["artifact"]]
        if step["depends_on"]:
            cmd += ["--depends-on", step["depends_on"]]
        cmd += ["--needs-detail", "--plan", str(PLAN)]

        print("run: " + " ".join('"%s"' % c if " " in c else c for c in cmd))
        proc = subprocess.run(cmd, shell=False, cwd=str(ROOT),
                              capture_output=True, text=True,
                              encoding="utf-8", errors="replace")
        if proc.stdout.strip():
            print(proc.stdout.strip())
        if proc.returncode != 0:
            if proc.stderr.strip():
                print(proc.stderr.strip())
            fail("plan.mjs add %s exited %d" % (step["id"], proc.returncode), cmd)


def main() -> int:
    data = load_plan()
    print("plan: %s" % PLAN)
    print("profile: %s" % data.get("profile"))
    print("contract_version: %s" % data.get("contract_version"))
    write_details()
    if data.get("steps"):
        print("steps already present (%d); details rewritten, add skipped" % len(data["steps"]))
    else:
        add_steps()
    print("DONE: %d steps in plan; next: validate, harness-preflight, harness-approve, gate"
          % len(data.get("steps") or STEPS))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
