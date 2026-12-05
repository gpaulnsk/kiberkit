# Киберкит Мини — PoC и рамки продукта

Дата: 05.12.2026. Ветка: `feat/kiberkit-mini`, worktree
`C:\Temp\!OpenCode-Kiberkit-Mini`. Старый продукт «Киберкит» 3.10.86
остаётся в `main` и поддерживается отдельно.

## 1. Цель

Заменить Киберпортал X в ките на собственный тонкий менеджер + upstream
mihomo. В режиме system proxy без TUN не нужны GUI Киберпортала, helper-служба
и UAC.

Название: **Киберкит Мини**.

## 2. Ядро

| Параметр | Значение |
|---|---|
| Ядро | mihomo (Clash.Meta) |
| Версия | **v1.19.34** |
| Сборка | `windows-amd64-compatible` (GOAMD64=v1) |
| SHA256 zip | `CD6738D4648CC1A5F48049A1343B697AB510889D648F045C5C780FC1AB443A79` |
| URL | `https://github.com/MetaCubeX/mihomo/releases/download/v1.19.34/mihomo-windows-amd64-compatible-v1.19.34.zip` |
| Версия exe | `Mihomo Meta v1.19.34 windows amd64 with go1.26.11` |
| Фичи | `with_gvisor` |

Официальная документация подтверждает `type: masque`, включая
`network: h2`; наш профиль использует MASQUE h2.

## 3. Что проверялось

Изолированный экземпляр, live-кит не затрагивался:

- порт **7891** вместо 7890;
- DNS **127.0.0.1:1054** вместо 1053;
- external-controller **127.0.0.1:9091**, secret `poc`;
- `allow-lan: false`;
- `log-level: info`;
- `mihomo -d <temp> -f <config>`.

Проверены три источника профиля:

| Профиль | `mihomo -t` | Правил |
|---|---|---|
| `client5` | успешно | 394 |
| live владельца | успешно | 408 |
| `noprofile` | успешно | 394 |

## 4. Результаты

| Проверка | Результат |
|---|---|
| API `/version` | `v1.19.34` |
| Cloudflare trace | `warp=on`, `ip=104.28.244.73`, `colo=HEL` |
| `opencode.ai` | 200, 0,80 с |
| `youtube.com` | 200, 0,97 с |
| `hdd.by` | 200, 2,91 с |
| `dzen.ru` | 200, 0,59 с |
| `play.google.com` | 200, 0,96 с |
| Telegram SOCKS5 7891 | 200, 1,41 с |
| Скорость Cloudflare 20 МБ | **6,99 МБ/с** |
| Для сравнения live 7890 | 6,25 МБ/с |

Функционально ядро совместимо с профилями. 30-минутный soak завершён
05.12.2026: **PASS** (87/87 API, 87/87 проб, 0 ошибок), подробности —
`docs\MINI-SOAK.md`.

## 5. Что умеет mihomo, а что должна делать обвязка

| Возможность | mihomo | Обвязка «Мини» |
|---|---|---|
| MASQUE h2 / WARP | да | — |
| WireGuard VPS | да | — |
| fake-ip DNS, DoH | да | — |
| rule-providers, RULE-SET | да | — |
| mixed-port, mode rule | да | — |
| external-controller API | да | трей/окно |
| Системный прокси | нет | WinINET/WinHTTP |
| Трей, старт/стоп, профиль | нет | своя оболочка |
| Автозапуск | нет | HKCU Run |
| Обновление кита/профиля | нет | текущий API |
| Аренда/отчёты/Check-Site | нет | текущие API |
| TUN | да (нужен админ/служба) | отдельный этап |

## 6. Предлагаемая архитектура MVP

```
Киберкит Мини.exe / .ps1 (трей)
  ├─ configs\clientN | noprofile
  ├─ mihomo.exe -f <config> -d <data>
  ├─ system proxy 127.0.0.1:7890
  ├─ external-controller 127.0.0.1:9090 (свой UI)
  ├─ автозапуск HKCU
  ├─ обновление: kit + профиль по токену
  └─ Check-Site / lease / report
```

Без TUN: без службы, без UAC, без helper. Если TUN понадобится — отдельный
сервис и отдельный этап.

## 7. Не сделано / следующие шаги

1. ~~30-минутный soak с периодическими запросами и отслеживанием падений.~~
   Выполнен 05.12.2026: PASS, см. `MINI-SOAK.md`.
2. Сравнить live-профиль владельца на отдельном порту (YouTube VPS).
3. ~~Обвязка: запуск/остановка mihomo, системный прокси set/reset.~~
   Выполнено в MVP, см. `MINI-MVP.md`.
4. ~~Трей: профиль, логи, connections через API.~~ Трей и профиль
   выполнены; окно connections — нет.
5. Автозапуск, обновление профиля и кита, uninstall — выполнены
   в MVP; сайт <https://kiberkit.duckdns.org/mini/> опубликован.
   Осталось: подпись exe и живой прогон с реальным token.
6. Решение по TUN: нужен ли он в «Мини» вообще.
7. GPL-комплаенс mihomo, подпись exe, сборка установщика.

## 8. Риски

- MASQUE h2 работает в PoC, но нужен длительный soak и проверка на разных ISP.
- Системный прокси нужно корректно снимать при выходе/падении.
- GPL mihomo: при раздаче бинарника — исходники/оферта.
- Неподписанный exe и SmartScreen.
- Два продукта — две ветки релизов и поддержки.

## 9. Правила ветки

- `main` / `kiberportal/main` — старый «Киберкит», не трогать.
- `feat/kiberkit-mini` — только «Мини».
- Секреты, профили и `configs\` в git не попадают.
- Перед изменениями старого продукта — отдельная ветка/сессия.

## 10. PoC-данные в папке

`poc\` перенесён из временной папки и в git не попадает (содержит ключи):

```
poc\bin\mihomo-windows-amd64-compatible.exe
poc\data\config.yaml          client5, 7891 / DNS 1054 / API 9091
poc\data-live\config.yaml     live владельца, 7892 / 1055 / 9092
poc\data-noprofile\config.yaml noprofile, 7893 / 1056 / 9093
poc\mihomo.out.log
```

Запуск вручную:

```
poc\bin\mihomo-windows-amd64-compatible.exe -f poc\data\config.yaml -d poc\data
```

Перед стартом проверить, что 7891/1054/9091 свободны. После теста процесс
остановить; system proxy не трогать.
