# Публикация Киберкит на GitHub

Черновик-чеклист от 12.12.2026. Цель — бесплатный open-source релиз
Киберкит/Админ/серверной части. Продажи нет, максимум — публичный
репозиторий и релизы. Code signing (SignPath Foundation) — позже, после
стабилизации проекта.

Файл — ориентир при доделке. Пункты `[ ]` отмечать по мере выполнения.

## 1. Что публикуем и что оставляем приватным

Рекомендуемый вариант — **чистый публичный репозиторий нового продукта**,
а не весь текущий рабочий монорепозиторий.

Публиковать:

- `Kiberkit/` — клиент Киберкит (без `configs/`, `data/`, `logs/`, `backups/`,
  `core/*.exe`, `bin/kk-keygen.exe`, `bootstrap/warp.yaml`);
- `admin/` — админка (без `settings.json`, `data/`, `logs/`);
- `server/` — control plane и примеры конфигов (без `config.json`,
  `control.db`, `admin.token`);
- `shared/` — схемы, keygen-исходники, версии, тесты;
- `tools/` — только публично полезные сборщики/проверки, без live-путей
  и секретов;
- `rules/base.yaml` — если правила не содержат приватных данных;
- `docs/` — публичные руководства, архитектура, API, безопасность;
- `LICENSE`, `NOTICE`, `README.md`, `CHANGELOG.md`, `SECURITY.md`,
  `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`.

Не публиковать (или вынести в приватный репозиторий):

- `AGENTS.md`, `SESSION_STATE.md`, `PROGRESS.md`, `HANDOFF.md`,
  `ROUTE-HANDOFF.md`, `.opencode/` — внутренние заметки и handoff;
- `artifacts/` — рабочие выгрузки, отчёты, VPS-пробы;
- `SECRETS.local.md`, `kiberkit/configs/`, `kiberkit/this-config/`,
  `Kiberkit/configs/`, `Kiberkit/data/`, `Kiberkit/logs/`, `Kiberkit/backups/`;
- `kiberkit/` — старый кит/легаси, если не хотите поддерживать его публично;
  лучше отдельный `legacy/`-архив или приватный репозиторий;
- `poc/`, `sandbox_share/`, бэкапы, `*.log`, `*.exe`, `*.zip`, `*.db`,
  `*.token`, `*.key`, `*.conf`.

Решение по старому киту и серверным секретам зафиксировать в README.

## 2. Аудит текущего репозитория

Уже хорошо:

- `.gitignore` закрывает `SECRETS*.md`, `Kiberkit/bootstrap/warp.yaml`,
  `Kiberkit/configs/`, `Kiberkit/data/`, `Kiberkit/logs/`, `Kiberkit/core/*.exe`,
  `Kiberkit/bin/kk-keygen.exe`, `Kiberkit/settings.json`, `server/config.json`,
  `server/control.db`, `server/admin.token`, `artifacts/Kiberkit*`;
- `SECRETS.local.md` не в git и не встречается в истории;
- `Kiberkit/bootstrap/warp.yaml` не в git и не встречается в истории;
- крупных файлов >1 МБ в git нет;
- для mihomo есть `Kiberkit/core/LICENSE` (GPL-3.0) и
  `Kiberkit/core/SOURCE-OFFER.txt` с версией, ссылкой на исходники и SHA256.

Требует внимания:

- [ ] `kiberkit/bin/support-token.txt` — **в git**. Проверить, не живой ли
  это токен. Если да: отозвать/сменить, удалить из публичной ветки,
  при необходимости вычистить историю (`git filter-repo`).
- [ ] `docs/Kiberkit-TEST-TOKEN.md` — **в git**. Убедиться, что там только
  тестовый/фиктивный токен; иначе санитизировать и почистить историю.
- [ ] `artifacts/` — в git много внутренних файлов; убрать из публичного
  scope.
- [ ] `shared/versions.json` содержит `host: 46.226.165.226` и image id.
  Решить, публиковать ли IP; лучше заменить на пример/переменную.
- [ ] `Kiberkit/VERSION` = `0.2.0`, а `shared/versions.json` показывает
  client `0.1.4`. Синхронизировать версии.
- [ ] Корневой `VERSION` = `2.6.0` (старый кит) может путать. Для нового
  репозитория использовать версию Киберкит или убрать корневой VERSION.
- [ ] Нет корневого `README.md`, `LICENSE`, `SECURITY.md`,
  `CONTRIBUTING.md`, `.github/workflows/`.
- [ ] Внутренние `AGENTS.md`, `SESSION_STATE.md`, `PROGRESS.md`,
  `HANDOFF.md`, `.opencode/` не должны попасть в публичный repo.
- [ ] В истории git могут быть старые пути/секреты. Перед публикацией
  прогнать secret scan по всей истории.

## 3. P0 — до первого публичного push

### 3.1. Секреты и приватные данные

- [ ] Прогнать `gitleaks detect --source . --log-opts="--all"` или
  `trufflehog git file://. --only-verified`.
- [ ] Проверить `git log --all -- <путь>` для:
  `SECRETS.local.md`, `Kiberkit/bootstrap/warp.yaml`, `kiberkit/bin/support-token.txt`,
  `docs/Kiberkit-TEST-TOKEN.md`, `server/config.json`, `server/control.db`,
  `server/admin.token`, `kiberkit/configs/`, `Kiberkit/configs/`.
- [ ] Если секрет найден в истории — **сначала отозвать/сменить**, потом
  чистить историю; иначе он останется в старых коммитах.
- [ ] Убедиться, что в публичной ветке нет:
  WG private keys, WARP/MASQUE private keys, admin token, device tokens,
  control DB, реальных профилей клиентов, логов с IP/токенами.
- [ ] Проверить, что `kk-keygen.exe`, `mihomo.exe`, `*.zip` не попали в git.
- [ ] После публикации включить GitHub Secret Scanning и Push Protection.

### 3.2. Лицензии и сторонние компоненты

- [ ] Выбрать лицензию всего проекта. mihomo — **GPL-3.0**; если вы
  распространяете его бинарник вместе с Киберкит, релиз должен
  соответствовать GPL-3.0 (лицензия, source offer, доступ к исходникам).
  Не выбирать MIT только для оболочки, если в поставку входит GPL-бинарник.
- [ ] Добавить корневой `LICENSE` (вероятно GPL-3.0) и `NOTICE` с
  компонентами:
  - mihomo v1.19.34 — GPL-3.0, ссылка на исходники и SHA256;
  - `kk-keygen` — добавить лицензию на ваш Go-код;
  - AmneziaWG/amneziawg-go/tools — лицензии upstream;
  - Caddy — Apache-2.0;
  - Python stdlib — PSF.
- [ ] Сохранить `Kiberkit/core/LICENSE` и `Kiberkit/core/SOURCE-OFFER.txt` в
  релизе; не удалять при сборке.
- [ ] Проверить, что WARP/MASQUE-ключи не являются частью «исходников»;
  они должны быть конфигом клиента, а не файлом в git.
- [ ] Указать в README, что проект не связан с MetaCubeX/AmneziaWG/
  Cloudflare и использует их компоненты по их лицензиям.

### 3.3. Структура публичного репозитория

- [ ] Создать чистую ветку/репозиторий `kiberkit` (или `Kiberkit`).
- [ ] Перенести только публичный scope (см. раздел 1).
- [ ] Добавить `.gitattributes`:
  - `*.cmd text eol=crlf` (cmd.exe требует CRLF);
  - `*.ps1 text eol=lf` или `crlf` — зафиксировать одно поведение;
  - `*.yaml`, `*.md`, `*.json` — `text`;
  - `*.exe`, `*.png`, `*.ico`, `*.zip` — `binary`.
- [ ] Проверить, что `git ls-files` не содержит путей из раздела 1.
- [ ] Убедиться, что клонированный репозиторий собирается без локальных
  файлов из `C:\OpenCode\...`.

### 3.4. README и документация

- [ ] Корневой `README.md`: что это, статус (pilot/0.2.0), архитектура,
  поддерживаемая Windows, быстрый старт, сборка из исходников, ссылки на
  docs, лицензия, security, disclaimer.
- [ ] Не обещать «обход блокировок»; описывать как клиент личного
  WireGuard/AmneziaWG-VPN и указать, что ответственность за использование
  по законам страны — на пользователе.
- [ ] `docs/ARCHITECTURE.md`: компоненты, языки, потоки данных,
  где хранятся ключи, что делает сервер.
- [ ] `docs/CLIENT-GUIDE.md`, `docs/ADMIN-GUIDE.md`, `docs/SERVER.md`,
  `docs/API.md`, `docs/TROUBLESHOOTING.md`.
- [ ] `docs/SECURITY.md`: модель угроз, приватный ключ не уходит на сервер,
  admin API только loopback/SSH, как сообщать об уязвимости.
- [ ] `CHANGELOG.md` по Keep a Changelog; `CONTRIBUTING.md`;
  `CODE_OF_CONDUCT.md`; шаблоны issue/PR.
- [ ] Скриншоты без реальных имён клиентов, IP, токенов и профилей.

### 3.5. Версии и артефакты

- [ ] Синхронизировать `Kiberkit/VERSION`, `shared/versions.json`, тег релиза.
- [ ] Определить SemVer: `0.2.0` для Киберкит, отдельные версии админки и
  серверного control plane.
- [ ] Не публиковать персональные бандлы `client4` и т.п.; только
  обезличенный `Kiberkit-<version>.zip`.
- [ ] В релиз класть: программу, `README`, `LICENSE`, `SOURCE-OFFER`,
  `SHA256SUMS`, пример профиля без ключей.
- [ ] Не класть в релиз `settings.json`, `configs/`, `data/`, логи,
  WARP-ключи, admin token.

## 4. P1 — CI, тесты, качество

- [ ] GitHub Actions:
  - Windows: `PSScriptAnalyzer`, парсинг всех `.ps1`, тесты из
    `shared/tests`, сборка `kk-keygen` из Go, сборка zip;
  - Linux: `python3 -m py_compile`, unit-тесты control API,
    `shellcheck` для `.sh`, `yamllint`;
  - Go: `go test ./...` в `shared/keygen`.
- [ ] Pester-тесты для ключевых PowerShell-функций (enrollment, updater,
  profile v2, admin lib).
- [ ] Python-тесты control API на временной SQLite и mock `wg0.conf`;
  без реального VPS и реальных ключей.
- [ ] `ruff`/`flake8` для Python, `PSScriptAnalyzer` для PowerShell,
  `shellcheck` для sh.
- [ ] Dependabot для Go/Python/GitHub Actions.
- [ ] CodeQL для Go/Python (PowerShell — через PSScriptAnalyzer).
- [ ] Проверка, что CI не требует секретов и не ходит на боевой VPS.
- [ ] Тест чистой Windows: распаковать релиз, запустить, pending/approve
  на mock-сервере, проверить system proxy и автозапуск.
- [ ] Регрессия: старый клиент 0.1.4 и текущий 0.2.0 не ломаются.

## 5. P2 — релиз, подпись, GitHub

### 5.1. Релизный процесс

- [ ] Заморозить фичи, обновить версии и CHANGELOG.
- [ ] Собрать артефакты из чистого клона, а не из рабочей папки.
- [ ] Сгенерировать `SHA256SUMS`.
- [ ] Создать тег `v0.2.0`, GitHub Release с описанием и ассетами.
- [ ] Включить GitHub Artifact Attestations:
  `actions/attest-build-provenance`; пользователи смогут проверить
  `gh attestation verify`.
- [ ] Проверить скачивание релиза с чистого компьютера.
- [ ] Обновить `latest`/`pilot` манифесты, если они публичные.
- [ ] Не публиковать серверные токены и приватные профили в release.

### 5.2. Настройки GitHub

- [ ] Public repo, description, topics, license, README.
- [ ] Защита `main`: PR, обязательные checks, запрет force-push.
- [ ] Защита тегов `v*`.
- [ ] Secret Scanning + Push Protection.
- [ ] Dependabot alerts.
- [ ] Issues/Discussions, шаблоны, `SECURITY.md`.
- [ ] 2FA у владельца; подпись коммитов/тегов GPG или SSH.
- [ ] Ограничить Actions permissions; пиновать actions по SHA.
- [ ] Не публиковать admin API наружу; серверный конфиг — loopback.

### 5.3. SignPath Foundation — позже

Подаваться после 2–3 стабильных релизов и зелёного CI.

- [ ] Публичный репозиторий и OSI-лицензия.
- [ ] Воспроизводимая сборка из тега.
- [ ] Нет непрозрачных бинарников: `kk-keygen` собирать из Go;
  `mihomo` — официальный релиз с pinned version/SHA256 или сборка из
  исходников; всё документировать.
- [ ] CI-джоба сборки, готовая к вставке SignPath signing step.
- [ ] README/security/changelog и история проекта.
- [ ] Заявка в SignPath Foundation; издатель будет SignPath Foundation,
  не «Киберкит».
- [ ] Если откажут: спросить причину, исправить, переподать; запасной
  вариант — Certum Open Source (льготный/пробный) или неподписанные
  релизы с SHA256 + attestations.

## 6. Definition of Done для публикации

Публикация считается готовой, когда:

- [ ] `git clone` с GitHub собирается по README без локальных секретов;
- [ ] secret scan по всей истории чист;
- [ ] лицензии и `NOTICE`/`SOURCE-OFFER` комплектны;
- [ ] CI зелёный на Windows/Linux/Go;
- [ ] релизный zip проверен на чистой Windows;
- [ ] в релизе нет ключей, токенов, персональных профилей и логов;
- [ ] README, ARCHITECTURE, CLIENT/ADMIN/SERVER, SECURITY, CHANGELOG есть;
- [ ] версии и тег совпадают;
- [ ] старый клиент 0.1.4 не сломан;
- [ ] есть SHA256SUMS и artifact attestation;
- [ ] понятно, как сообщить об уязвимости и как собрать самому.

## 7. Что не делать сейчас

- не подаваться в SignPath до стабильных релизов;
- не покупать OV/EV без необходимости;
- не переписывать всё на C# ради публикации;
- не публиковать старый кит, `AGENTS.md`, `SESSION_STATE.md`,
  `PROGRESS.md`, `HANDOFF.md`, `artifacts/` и `.opencode/`;
- не добавлять сторонние интеграции до готовности текущего ядра;
- не коммитить `mihomo.exe`, `kk-keygen.exe`, WARP-ключи и клиентские
  профили.
