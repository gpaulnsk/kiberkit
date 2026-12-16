# План: review, MVVM, мультисерверность и развёртывание Киберкита

Дата: 16.12.2026. Статус: основные этапы выполнены (WIP-сборка и тесты на VM — PASS).

## Цель

1. Провести полное review логики клиентов, админок, ядра и сервера, исправить ошибки
   и подготовить код к MVVM.
2. Перевести UI-проекты на MVVM (общие ViewModel/команды в Core).
3. Добавить управление несколькими серверами, перенос клиентов между серверами,
   установку/развёртывание/настройку и обновление сервера по SSH.
4. Убрать старое название из активного кода, интерфейса, серверных файлов и
   документации; компоненты — Киберкит, Киберкит Админ, Киберкит Сервер.

## Этап 0. Review и исправления — выполнено

- Отчёт review: `docs/REVIEW-20261216.md`.
- Исправлены критичные места: SSRF-проверка ссылок, активный device-token для
  отчётов, сериализация записи шаблона (`TEMPLATE_LOCK`), идемпотентный
  `admin_revoke`, UTF-8 вывода SSH, HTTPS-ограничение `AdminApiClient`,
  миграция ключа при регистрации, путь `device-token.txt` в Android-клиенте,
  статус подключения в WPF, временный файл и версии в `UpdateService`,
  валидация `RemoteDir`, timeout/отмена SSH-команд.
- Синтаксис: Python `py_compile`, сборка всех .NET-проектов и 86 unit-тестов —
  PASS.

## Этап 1. Бренд «Киберкит» — выполнено

- `Kiberkit.Core.Runtime` (бывшее легаси-имя); `ClientSettings` (бывшее
  легаси-имя); каталог клиента `%APPDATA%\Kiberkit\Client` с миграцией
  старого каталога при первом запуске; env `KK_CLIENT_ROOT`.
- Обновлены серверные файлы, установщик, схема профиля, документация, сайт.
- Удалены устаревшие легаси-каталоги/скрипты/доки старого названия.
- В активных текстах/интерфейсе старое название отсутствует (кроме служебной
  константы миграции legacy-каталога в `ClientPaths.cs`).

## Этап 2. MVVM — выполнено

- `Kiberkit.Core/Mvvm`: `ObservableObject`, `RelayCommand`, `AsyncRelayCommand`,
  `AsyncRelayCommand<T>` (без внешних зависимостей).
- Киберкит Админ Windows и Android — общий `AdminMainViewModel`: серверы,
  заявки, клиенты, отчёты, проверка ссылок, перенос, деплой/обновление;
  XAML/MAUI — привязки и команды, code-behind — окно/трей/диалоги/платформа.
- Windows-клиент — `ClientMainViewModel` + платформенные сервисы; XAML на
  `Binding`/`Command`, code-behind — трей, окно, lifecycle.
- Android-клиент — `ClientMainViewModel` + `IClientPlatform`/`AndroidClientPlatform`;
  XAML на привязках, code-behind — оболочка страницы.

## Этап 3. Мультисерверность и перенос — выполнено (MVP)

- `ServerProfile`/`ServerRegistryStore` (`servers.json`, миграция старых
  настроек), выбор активного сервера, переключение серверов в Windows/Android
  админке.
- Сервер: `GET /api/v2/admin/clients/<id>/export`,
  `POST /api/v2/admin/clients/import` (слот/пир/профиль/новый device token),
  `GET /api/v2/admin/status` (версия, число правил, `public_url`), `kkctl
  status|export|import`.
- Админка: «СЕРВЕРЫ», «ПЕРЕНЕСТИ КЛИЕНТА» на выбранный сервер с подтверждением,
  отзывом исходного и сохранением пакета переноса в `transfers/`
  (профиль, токен, control_url, слот/IP).
- Шаблон профиля поддерживает `__KK_ENDPOINT_HOST__`/`__KK_ENDPOINT_PORT__`.

## Этап 4. SSH-развёртывание и обновление — выполнено (MVP)

- `ServerDeployService` (SSH/SCP, `RemoteDir`, `accept-new`, таймаут),
  загрузка `/updates/server/latest.json` с проверкой SHA-256.
- `server/deploy_vps.sh`: install/update, установка зависимостей, бэкап/откат,
  config с endpoint/public_url, admin.token, unit, Caddy `/api/v2/*`,
  health-check; `server/merge_template.py` объединяет только секцию `rules:`.
- Админка Windows: «ПРОВЕРИТЬ SSH», «УСТАНОВИТЬ / ОБНОВИТЬ СЕРВЕР»;
  Android: реестр серверов и переключение (SSH-деплой только Windows).
- Сервер обновлён на VPS (0.5.19 + новые API); проверены status, export/import,
  SSRF-ответ 400, клиентский отчёт с активным токеном.

## Этап 5. Релиз и финальная проверка — выполнено (0.6.0, 0.6.1)

- [x] Сборка всех проектов и 87 unit-тестов PASS.
- [x] Проверка API на VPS: status/export/import/revoke, SSRF, client report.
- [x] Финальный релиз 0.6.0: манифесты/сайт, установка админки/сервера.
- [x] Остаточные пункты review 0.6.1: rate-limit/TTL токенов, lock
  `ResourceRuleApplier`, `MihomoProcess`, Android VpnService race; live-тесты
  сервера на VPS PASS.
- [x] Импорт пакета переноса на клиенте (0.6.2): Core importer/control-url,
  кнопки Windows/Android, CLI `--import-transfer`.
- [x] Автоматическая установка AmneziaWG на чистом VPS (0.6.3): docker/caddy,
  образ amnezia-awg2 (pinned amneziawg-go), wg0.conf/wg-контейнер/ip_forward/NAT,
  Caddy HTTP для IP-теста, WARP-ключи из env; проверено на чистом Ubuntu 24.04
  (install/API/E2E-туннель Windows-клиентом 204).
- [x] Ручной E2E Android на эмуляторе (Android 15/API 35, 0.6.4): enrollment/
  approve, tun0, Chrome через VPS/DIRECT/WARP; исправлен VPN DNS (Private DNS).
- [ ] Остаётся: персистентность rate-limit между рестартами сервера (счётчики
  в памяти).
