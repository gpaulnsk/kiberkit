# Roadmap Киберкита

Статусы: ✅ выпущено · 🚧 в работе · ⏳ следующее · 💤 отложено.

| Версия | Название | Что входит | Статус |
|---|---|---|---|
| **2.0.0** | baseline | 20 клиентов, 372 правила, раздача `kiberkit-client-distr`, тег `kiberkit-2.0.0-r372-baseline` | ✅ |
| **2.1.0** | полу-переносимая платформа | `rules/base.yaml`, `build_profiles.py`, `promote_profiles.ps1` + откат, `opencode.json`, `tools/field/*`, `docs/FIELD-CYCLE.md`, `docs/CLIENT-GUIDE-RU.md`, `preflight.ps1`, `make_remote_pack.ps1`, тег `kiberkit-2.1.0-r372-portable` | ✅ |
| **2.2.0** | анализатор у клиента | `kiberkit/bin/analyzer.ps1` (три маршрута, вердикты, `bin/reports/report-*.json`), включён в архив Киберкита + `VERSION` внутри | ✅ |
| **2.3.0** | сайт раздачи | домен `kiberkit.duckdns.org`, Caddy на VPS (80/443, LE), `/latest.json`, `releases/<ver>/`, `publish_release.ps1` | ✅ |
| **2.4.0** | обновление у клиента | `update-kit.ps1`: версия, sha256, бэкап, замена программы/правил без потери профиля, `-Check/-DryRun/-Force/-Rollback` | ✅ |
| **2.5.0** | приём отчётов | `POST /api/report` с токеном, `/opt/kit-inbox`, `tools/ingest_reports.py` → предложения правил | ⏳ |
| **2.6.0** | Telegram-прокси в Киберките | персональные MTProto-секреты (21 пользователь), `mtproto.txt` в профиле (3 ссылки), `kiberkit/tg-proxy.ps1` (`status/add/port`), нагрузка проверена | ✅ |
| **2.7.0** | один клик | `Start.cmd` + `Start-All.ps1`: UAC, автообновление, автозапуск, старт Киберкита, проверка порта, статус `READY` | ✅ |
| 2.8.0 | подпись exe | Authenticode (нужен бюджет: Azure ~$10/мес или OV ~€100–200/год) | 💤 |
| — | Xray fallback на 443 | транспорт для сетей, где 8443 закрыт | 💤 |

Схема версий: `2.<этап>.<правка>+r<число правил>`. Тег на каждый выпуск,
`CHANGELOG.md` — запись, `VERSION` — одна строка.

## Что означает «в работе»

- 🚧 2.2.0: анализатор готов и проверен локально (10/10 `ok`, отчёт пишется).
  Осталось: положить `analyzer.ps1` и `VERSION` в архив Киберкита (сборщик обновлён),
  пересобрать `kiberkit-distr`, отметить в `CHANGELOG.md` и поставить тег
  `kiberkit-2.2.0-r372-analyzer`.
- Дальше по плану — 2.3.0 (сайт). Для неё нужен домен DuckDNS (действие человека)
  и установка Caddy на VPS на портах 80 + 9443 (443 занят amnezia-xray).
