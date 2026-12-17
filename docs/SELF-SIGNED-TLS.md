# Самоподписанный TLS-сертификат сервера без домена (поколения + pin)

Реализовано в ветке `feat/wpf-maui` (кандидат 0.7.0, поверх 0.6.6).
Проверено end-to-end на втором VPS `77.221.137.215`; рабочий сервер
`46.226.165.226` (домен + Let's Encrypt) не затрагивался и остаётся вне
managed TLS.

## Сервер

- `server/tls_manager.py`:
  - выпускает self-signed RSA-2048 сертификат через `openssl` на 100 лет
    (`-days 36500`) с `subjectAltName=IP:<host>` (или `DNS:<host>`), без CA;
  - каждое поколение (`tls/state.json`, `generations[]`) получает свой порт,
    начиная с 8443 (443 оставлен под будущий домен), свой `id`, `cert_pin`
    (SHA-256 сертификата в lowercase hex), ключи в `/etc/caddy/kk-tls/gen<id>/`
    (`key.pem`: `root:caddy 0640`, каталоги `root:caddy 0750`);
  - **один Caddy-процесс не может надёжно отдавать два сертификата с одинаковым
    SAN на разных портах** (Caddy 2.6 выбирал старый сертификат по SNI), поэтому
    для каждого активного поколения создаётся отдельный systemd-юнит
    `kk-caddy-gen<id>.service` с одним сайтом и `admin off`; системный
    `caddy.service` при managed-режиме отключается/останавливается;
  - `deploy`, `rotate`, `retire`, `apply`, `info`. Конфиг Caddy валидируется
    (`caddy validate --adapter caddyfile`) до применения; при ошибке запуска —
    откат файлов/юнитов; `retire` удаляет юнит, конфиг и каталог ключей старого
    поколения;
  - `deploy_vps.sh` вызывает `tls_manager.py deploy` для IP/self-signed и
    передаёт `tls_manager.py` в составе серверного пакета.
- `server/kk_control.py`:
  - миграция колонок `tls_gen` в `requests` и `clients`;
  - `GET /api/v2/info` — публичная информация и текущий TLS (`id`, `url`,
    `cert_pin`);
  - `GET /join` — HTML-страница подключения с кнопкой
    `kiberkit://enroll?server=...&pin=...&name=...`, ссылкой на релизы и
    пояснением про самоподписанный сертификат;
  - `POST /api/v2/client/checkin` (Bearer device token) — по заголовку
    `X-KK-Tls-Gen` (его добавляет Caddy в `reverse_proxy`) отмечает поколение
    клиента и возвращает `tls.current`; при переходе последнего активного
    клиента на новое поколение старое автоматически удаляется (`retire`);
  - `POST /api/v2/admin/tls/rotate` (`X-Admin-Token`) — новое поколение,
    старые с активными клиентами остаются работать; ответ — `server_status()`;
  - `GET /api/v2/admin/status` содержит блок `tls` (`managed`, `current`,
    `generations[]` со счётчиком `clients`);
  - `approve_request_locked`/импорт/заявка сохраняют `tls_gen`;
  - `route_post` всегда вычитывает и кэширует тело запроса (сброс кэша в
    `do_POST`), чтобы keep-alive от Caddy не ломался на действиях, игнорирующих
    тело;
  - `kkctl.py`: `tls-rotate`, `tls-status`.
- Старый доменный сервер: `tls_manager.deploy` возвращает `handled=0`;
  `patch_caddy.py` добавляет маршруты `/api/v2/info`, `/api/v2/client/*`,
  `/join*` в существующий Caddyfile.

### Переход на HTTPS-домен (позже)

Достаточно указать в админке `Control URL = https://<домен>` (порт 443) и
выполнить деплой: `tls_manager` создаст поколение `kind=domain` (без директивы
`tls`, Caddy сам получает ACME-сертификат), старое IP+pin поколение остаётся
на своём порту, пока клиенты не перейдут на домен; затем удаляется автоматически.

## Клиенты и ядро (Core)

- `Runtime/ServerJoinLink.cs`: `CertPin` (нормализация/валидация SHA-256),
  `ServerJoinLink` (сборка/разбор `kiberkit://enroll?...` и `/join`),
  `ClientServerSettingsStore` (`data/server.json` — сервер регистрации до
  установки профиля), `ServerJoinLinkApplier`.
- `Runtime/ClientControlUrl.cs`: `cert-pin.txt` рядом с `control-url.txt`,
  приоритет `KK_ENROLL_SERVER`/`KK_ENROLL_PIN` → профиль → глобальный сервер,
  `WriteConnection`/`WritePin`; `cert_pin` в пакете переноса.
- `Runtime/PinnedHttp.cs`: `PinnedHttp.CreateClient(pin)` — `SocketsHttpHandler`
  с `RemoteCertificateValidationCallback`, сверяющим SHA-256 сертификата и
  срок действия; без pin — обычная проверка публичной цепочки.
- `EnrollmentClient.CreatePinned`, `CheckinAsync`, `GetInfoAsync`.
- `ServerTlsSync.CheckinAsync`: на старте/после обновления клиента отправляет
  checkin; при смене поколения проверяет новый сервер по новому pin через
  `/api/v2/info`, переписывает `control-url.txt`/`cert-pin.txt`/`server.json` и
  делает checkin уже на новом поколении (после чего сервер может удалить
  старое). При ошибке проверки профиль остаётся на старом сертификате.
- `Qr/QrCode.cs`: собственный QR-энкодер (byte mode, ECC M, версии 1–10) и
  PNG-писатель без внешних зависимостей (~200 строк). Проверен декодером
  `zxing-cpp`.

## Админки

- `ServerProfile.TlsPin` (редактируется в WPF и Android), `AdminServerStatus.Tls`,
  `IAdminServerClient.RotateTlsAsync`.
- `AdminMainViewModel`: `TlsStatusText` (managed/домен, поколение, URL, pin,
  счётчики клиентов по поколениям), `JoinUrl` (`<current>/join`),
  `JoinWindowsLink` (`kiberkit://enroll?...`), `JoinQrPng` (PNG QR для `/join`),
  `RotateTlsCommand` с подтверждением; после `status`/`rotate` синхронизирует
  `ControlUrl` и `TlsPin` в `servers.json` и сбрасывает кэш HTTP-клиента.
- WPF: поле TLS PIN, кнопка «ПЕРЕВЫПУСТИТЬ СЕРТИФИКАТ», блок TLS и QR/ссылки с
  копированием. Android-админка: те же поля/кнопка/QR/ссылки; `AdminApiClient`
  создаётся через `PinnedHttp.CreateClient(profile.TlsPin, 25s)`.

## Клиенты

- **Windows:** протокол `kiberkit` регистрируется в `HKCU\Software\Classes`
  (и в `installer/kiberkit.iss`), аргумент `kiberkit://enroll?...` пишется в
  `data/pending-join.txt`; второй экземпляр сигналит событием `Kiberkit.Join`
  уже запущенному. `ProcessPendingJoinAsync` применяет сервер, открывает
  карточку регистрации; `CheckTlsAsync` вызывается на старте и периодически.
- **Android:** intent-filter `kiberkit://enroll` в `MainActivity`
  (cold/warm через `pending-join.txt` и `PendingJoinReady`), pinned enrollment,
  `CheckTlsAsync` на старте; после ротации на сервере переключается и получает
  новый профиль.

## Проверка (17.12.2026)

- Unit-тесты: **105 PASS** (включая новые `TlsJoinTests` и тест админки на
  TLS/QR/ссылку); VM-сборка Core/WPF/Admin/Maui/Tests и Android-админки — OK.
- Второй VPS `77.221.137.215` (`Ubuntu 24.04`, Caddy 2.6, per-gen units):
  - Python E2E: register → approve → poll (`control_url`/`cert_pin`) → checkin →
    rotate (старое поколение остаётся с 1 клиентом) → checkin со старого порта
    получает новый URL/pin → checkin на новом поколении → старое удалено
    (порт закрыт, `/etc/caddy/kk-tls/gen<old>` и юнит исчезли);
  - сейчас на сервере одно текущее поколение **gen10**, `https://77.221.137.215:8452`,
    pin `68f0170b677be3422e093dacf45fd21c8174f3fbf3b02fb4db85a95f0568b1ac`,
    0 активных клиентов (тестовые отозваны); `caddy.service` inactive/disabled,
    активен только `kk-caddy-gen10.service`; ротация при 0 клиентов через
    HTTPS-админку отвечает со старого порта и удаляет старое поколение
    отложенным таймером (2 с);
  - реальный `PinnedHttp` из Core на VM: правильный pin → `GetInfoAsync` OK,
    неверный/пустой pin → `HttpRequestException`.
- Android-эмулятор (API 35, VM 101): установлен подписанный APK 0.6.6 с
  изменениями; deep link `kiberkit://enroll?...` открыл приложение, сохранил
  сервер+pin; enrollment через pinned HTTPS → заявка на сервере → approve →
  профиль установлен; после ротации сервера (gen8→gen9) перезапуск клиента
  показал «Сертификат обновлён», сервер удалил gen8 (0 клиентов на старом).
- Android-админка 0.6.6: запущена на эмуляторе, QR-код и TLS-блок отрисованы
  (на старом сервере без pin — QR ведёт на `/join`).

## Ограничения / заметки

- X.509 не бывает «бессрочным»: используется срок 100 лет и ручная ротация из
  админки.
- Без pin (публичный домен) проверка идёт обычной цепочкой CA.
- `kiberkit://enroll` на уже одобренном клиенте другого сервера только
  сохраняет глобальный сервер регистрации; существующий профиль/ключ не
  перезаписываются.
- Старый доменный сервер `46.226.165.226` нужно обновить серверным пакетом
  отдельно (после проверки на втором VPS), тогда `patch_caddy.py` добавит
  новые маршруты и `/api/v2/info`/`/join`.
