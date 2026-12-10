# Пилот client4 — 0.2.0

Готовый архив для клиента (короткая ссылка):
<https://kiberkit.duckdns.org/c4>
(размер `23 516 423`, sha256
`5285D8A7169364478F55A73C93A1F24FCEDEFEC96D24DD53F2917F9EE1A93D73`).
Внутри, в корне: `START.cmd`, `DIAGNOSTICS.cmd`, `README.txt`,
`install-pilot.ps1` и папка `payload` 0.2.0.

Пилотный канал обновления: `https://kiberkit.duckdns.org/mini/pilot/`.
Основной `/mini/latest-mini.json` остаётся 0.1.4 и не затрагивается.
Payload 0.2.0: `kiberkit-mini-0.2.0.zip`, sha256
`90EC45FEE549495DED722182C5AFF0D2EA4B1D9E68DB2075D470B0BA8F14154E`.

## Что делает клиент

1. Открывает <https://kiberkit.duckdns.org/c4> — скачивается `c4.zip`.
2. Распаковывает: правой кнопкой → «Извлечь всё» → «Извлечь».
   Появляется папка `c4`, в ней `START.cmd`.
3. Запускает `START.cmd`. Скрипт останавливает старый Mini, делает бэкап,
   обновляет программу до 0.2.0, сохраняет `configs/data/settings`,
   открывает окно заявки с именем client4 и сам отправляет заявку.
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

Поэтому на client4 нужно **повторно скачать обновлённый архив** по короткой
ссылке <https://kiberkit.duckdns.org/c4>, распаковать и запустить
`START.cmd`. Новая заявка не создастся: скрипт увидит
`data\enrollment.json`, сразу получит `approved`, установит профиль и
запустит трей.

## На client4

1. Открыть <https://kiberkit.duckdns.org/c4>, скачать `c4.zip`.
2. Распаковать: правой кнопкой → «Извлечь всё» → «Извлечь».
3. Открыть папку `c4`, запустить `START.cmd`.
4. Заявка уже одобрена; окно должно показать «Подключено», трей
   запустится сам.
5. Проверить ChatGPT/Gemini/YouTube, Avito, AliExpress, Telegram,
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
