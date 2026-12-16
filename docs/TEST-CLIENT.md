# Тестовый клиент `kk-wpf-test`

Дата: 13.12.2026. Выделен для проверки WPF-Киберкит и нового клиента на VM 100.

## Что создано

- Имя: `kk-wpf-test`, IP `10.8.2.22`, слот **22**.
- Control client id: `client_886080df4b4a1b4d`.
- Enrollment: запрос → approve слота 22 → профиль выдан (27 038 байт),
  device-token сохранён только на VM.
- Пиры: старый невыданный пир client22 (`10.8.2.22`) снят с сервера
  перед выдачей. Бэкап: `/opt/amnezia/wg0.conf.bak-testslot-20261212-191402`.
  Если старый client22 кому-то выдан — его конфиг больше не действителен.

## Где лежит на VM 100 (`server2025`)

`%APPDATA%\Kiberkit\Kiberkit` (пользователь `OpenCode-Admin`):

- `configs\kk-wpf-test\profiles\kk-wpf-test.yaml` — выданный профиль;
- `configs\kk-wpf-test\device-token.txt` — токен устройства;
- `data\wg-private.key` — локальный ключ (в git не попадает);
- `settings.json` — профиль `kk-wpf-test`;
- `core\mihomo.exe` — ядро для тестов.

## Проверка

`Kiberkit.Windows.Wpf.exe --selftest --out <file>`:

- gstatic через прокси — 204;
- deepl.com через прокси — 200 (маршрут VPS);
- exit IP может быть ISP/WARP — не показатель; VPS подтверждается deepl;
- handshake на сервере: endpoint хоста, трафик растёт;
- системный прокси ставится и сбрасывается, ядро останавливается.

## Особенность WARP

На этой VM WARP/MASQUE нестабилен. Поэтому `RuntimeConfig` добавляет
`DOMAIN-SUFFIX,kiberkit.duckdns.org,DIRECT` перед правилами профиля,
чтобы rule-provider'ы грузились без WARP. В обычной сети это не мешает.

## Удаление тестового клиента

`python3 /opt/kiberkit-control/kkctl.py revoke client_886080df4b4a1b4d`
(снять пир и пометить клиента revoked). Локальные файлы на VM удалить
вручную; в git они не попадают.

## Android-клиент `kk-android-test`

- Слот **21**, IP `10.8.2.21`, control client id
  `client_bcd5ee1737f73251`, approval `req_bae83f7f361dc9d6`.
- Старый невыданный пир слота 21 снят с бэкапом
  `/opt/amnezia/wg0.conf.bak-testslot-20261213-070302`.
- Enrollment пройден из приложения на `kk-ui`: заявка → approve →
  профиль установлен в `files/configs/kk-android-test/profiles/`,
  ключ в `files/data/wg-private.key`; VPN поднялся автоматически.
- Удаление: `kkctl.py revoke client_bcd5ee1737f73251`.

