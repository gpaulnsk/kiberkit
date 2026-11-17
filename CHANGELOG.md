# CHANGELOG — киберкит

Формат: `KIBERKIT <мажор>.<минор>.<патч> + rules.<N>`, где N — число правил в профиле.
Тег = принятое состояние. Details — `PROGRESS.md`, `docs\TG-PROXY.md`,
`docs\PORTABLE-FIELD-PLAN.md`.

## 2.0.0+r372 — 18.11.2026 (baseline)

Первое версионированное состояние кита перед переводом на полу-переносимую
платформу. Тег: `kiberkit-2.0.0-r372-baseline`.

- Приложение: `KiberportalX 2.0.1+2026081265`.
- 20 профилей, **372 правила**, блок `rules:` идентичен во всех (hash `da69401c78a2`).
- Маршрутизация: OpenCode → VPS, Дзен и `egegesh.ru`/`myttk.ru` → DIRECT,
  `rutracker.org` + 280 доменов → VPS, 32 домена → DIRECT.
- Раздача: `kiberkit-client-distr\kiberkit-distr\kiberkit-*.zip` +
  `client-profiles\clientN.zip` (20 шт.).
- Telegram: собственный MTProto-прокси на VPS (порты 2443/2053/10443,
  fake-TLS, middle-proxy) — `docs\TG-PROXY.md`.
- Инструменты: `tools\lists_sync.py` (реестр), `tools\verify_kit.py`,
  `tools\build_profiles.py` появляется в 2.1.0.
