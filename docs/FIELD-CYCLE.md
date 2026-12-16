# Полевой цикл: как возить кит к клиенту

> С 18.11.2026 основная схема — **сайт + обновление у клиента**
> (`docs\CLIENT-GUIDE-RU.md`, `CLIENT-UPDATE.md`): кит скачивается с
> `https://kiberkit.duckdns.org`, обновляется `update-kit.ps1`. Полевой выезд с
> флешкой нужен там, где у клиента нет интернета или надо снять диагностику без
> сети. Ниже — именно этот вариант.

Короткая инструкция. Подробности — `docs\PORTABLE-FIELD-PLAN.md`.

## Дома (подготовка)

```powershell
powershell -ExecutionPolicy Bypass -File tools\field\make_field_kit.ps1 -Client 3 -Out E:\kiber-field
```

Получается ~146 МБ:

```
E:\kiber-field\
├── project\        git-клон, ветка field/client3-<дата>
├── kit\            программа кита + конфиг ТОЛЬКО client3
├── profile\         копия профиля client3 (для восстановления)
├── rules\base.yaml  правила маршрутизации (их и правим в поле)
├── reports\         сюда collect.ps1 кладёт диагностику
├── patches\         сюда bring_back.ps1 кладёт офлайн-патч
└── field.ps1 collect.ps1 bring_back.ps1 README-FIELD.txt
```

## В поле

1. `field.ps1` **от адКиберкитстратора** — поднимет кит, дождётся `127.0.0.1:7890`,
   выставит `HTTPS_PROXY` и запустит OpenCode (CLI/TUI) в `project\`.
   Если OpenCode не установлен — работать можно вручную, правила правятся в
   `project\rules\base.yaml`.
2. Правка маршрутизации:
   ```powershell
   cd project
   python tools\build_profiles.py --write      # staging build\profiles
   powershell -File tools\promote_profiles.ps1 # бэкап + проверка + раздача
   ```
3. Диагностика: `powershell -File collect.ps1` → `reports\field-<host>-<дата>.zip`.
4. Проверка: `tools\tg-proxy\tg-proxy.ps1 status` (Telegram), `curl -x 127.0.0.1:7890`
   по контрольным доменам.

## Возврат

```powershell
powershell -File bring_back.ps1            # коммит + push в исходный репозиторий
powershell -File bring_back.ps1 -Offline   # если сети нет: patches\*.patch
powershell -File bring_back.ps1 -Clean     # стереть профиль и отчёты с флешки
```

## Дома (после поля)

```powershell
git fetch origin
git log --oneline origin/field/client3-<дата> -5
git diff main origin/field/client3-<дата> -- rules/base.yaml
git checkout main
git merge origin/field/client3-<дата>          # только правила/скрипты
python tools\build_profiles.py --write
powershell -File tools\promote_profiles.ps1    # бэкап, проверка, раздача
python tools\verify_kit.py                     # PASS 20/20
```

Офлайн-вариант: `git am patches\0001-*.patch`.

## Правила безопасности

- На флешке — профиль **только одного** клиента; после возврата `-Clean`.
- Живые `kiberkit\configs` меняются **только** через `promote_profiles.ps1`.
- Перед выездом: `git status` чистый, тег `kiberkit-2.0.0-r372-baseline` на месте.
- Откат: `tools\rollback_profiles.ps1` (профили) или `git checkout <tag>` (код).
