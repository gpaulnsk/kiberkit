# Пилот client4 — 0.2.0

Готовый ZIP для клиента:
<https://kiberkit.duckdns.org/mini/pilot/KiberkitMini-Pilot-0.2.0-Client4.zip>
(размер `23 519 475`, sha256
`F6ED1DE62E1835AD9A60CD0AA777751F09E4F16806357305250682FEF4BFF8DE`).
Внутри — payload 0.2.0, `1-START-PILOT.cmd`, `2-DIAGNOSTICS.cmd` и
`README-PILOT-RU.txt`.

Пилотный канал обновления: `https://kiberkit.duckdns.org/mini/pilot/`.
Основной `/mini/latest-mini.json` остаётся 0.1.4 и не затрагивается.
Payload 0.2.0: `kiberkit-mini-0.2.0.zip`, sha256
`90EC45FEE549495DED722182C5AFF0D2EA4B1D9E68DB2075D470B0BA8F14154E`.

## Что делает клиент

1. Распаковывает ZIP в `C:\Temp\KiberkitMini-Pilot` (или на рабочий стол).
2. Запускает `1-START-PILOT.cmd`.
3. Скрипт останавливает старый Mini, делает бэкап, обновляет программу до
   0.2.0, сохраняет `configs/data/settings`, открывает окно заявки с именем
   client4 и сам отправляет заявку.
4. Клиент ждёт approve в админке владельца. Пока ждёт — работает DIRECT+WARP.
5. После approve профиль устанавливается, трей запускается автоматически.

Обновление 0.1.4 → 0.2.0 с пилотного канала проверено на временной копии:
`UPDATE_RESULT=UPDATED`, `version=0.2.0`, `configs/settings` сохранены,
bootstrap/keygen/enrollment на месте.

## Текущий статус client4

Заявка `req_95ce5da1cb4d9a3e` уже **approved**: клиент
`client_e35b58b47d71fcb7`, слот `98`, адрес `10.8.2.98`.
Старый peer `10.8.2.4` не тронут.

Окно на client4 было запущено старой сборкой и подвисло на синхронном
старте pending-ядра, поэтому статус не опрашивался. В новой сборке старт
асинхронный, старое окно закрывается установщиком, а при наличии
сохранённой заявки статус проверяется сразу при открытии.

Поэтому на client4 нужно **повторно скачать обновлённый ZIP** (ссылка та
же) и запустить `1-START-PILOT.cmd`. Новая заявка не создастся: скрипт
увидит `data\enrollment.json`, сразу получит `approved`, установит
профиль и запустит трей.

## На client4

1. Скачать ZIP:
   <https://kiberkit.duckdns.org/mini/pilot/KiberkitMini-Pilot-0.2.0-Client4.zip>.
2. Распаковать в `C:\Temp\KiberkitMini-Pilot` (не в Program Files).
3. Запустить `1-START-PILOT.cmd`; имя client4 и заявка отправляются сами.
4. На машине владельца открыть `KiberkitAdmin`, «Заявки», включить
   «Разрешить изменения», выбрать заявку client4, слот пустой (авто = 98)
   или свободный, нажать «Разрешить».
5. После approve профиль установится, трей запустится автоматически.
6. Проверить ChatGPT/Gemini/YouTube, Avito, AliExpress, Telegram,
   системный прокси `1 / 127.0.0.1:7890`, перезагрузку/автозапуск.

Ручной вариант (если ZIP не используется) — обновить `update-kit.ps1
-Server https://kiberkit.duckdns.org/mini/pilot`, затем `Enroll-Mini.cmd`.

## Откат

Старый профиль `configs\client4` не удаляется: перед установкой нового
профиля enrollment делает бэкап в
`backups\profile-before-enroll-client4-<timestamp>`. При ошибке:

```powershell
powershell -File C:\KiberkitMini\KiberkitMini.ps1 -Stop
# вернуть settings.json: profile=client4
powershell -File C:\KiberkitMini\KiberkitMini.ps1 -Start
```

На сервере старый peer client4 `10.8.2.4` не трогается до PASS; новый
пилотный peer получает отдельный слот (98).
