# Пилот client4 — 0.2.0

Пилотный канал: `https://kiberkit.duckdns.org/mini/pilot/`.
Основной `/mini/latest-mini.json` остаётся 0.1.4 и не затрагивается.
Пилотный zip: `kiberkit-mini-0.2.0.zip`, размер `23 512 742`, sha256
`93DF28304418D078947857E0CCA0DA0835BAB63995E12BAD6CC893582B7BCB99`.

Обновление 0.1.4 → 0.2.0 с пилотного канала проверено на временной копии:
`UPDATE_RESULT=UPDATED`, `version=0.2.0`, `configs/settings` сохранены,
bootstrap/keygen/enrollment на месте.

## На client4

Самый простой путь: скачать и запустить
<https://kiberkit.duckdns.org/mini/pilot/Pilot-Client4.cmd>.
Он обновит программу с пилотного канала до 0.2.0 и откроет enrollment.

Либо вручную:

1. Обновить программу с пилотного канала (без смены профиля):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File "C:\KiberkitMini\bin\update-kit.ps1" `
  -Server "https://kiberkit.duckdns.org/mini/pilot"
```

Ожидается `UPDATE_RESULT=UPDATED`, `version=0.2.0`.

2. Запустить `C:\KiberkitMini\Enroll-Mini.cmd`.
3. Ввести имя `client4`, отправить заявку.
4. Пока ожидание — проверить, что открываются сайты (DIRECT + WARP).
5. На машине владельца открыть `KiberkitAdmin`, «Заявки», включить
   «Разрешить изменения», выбрать заявку client4, слот оставить пустым
   (авто = 98) или указать свободный, нажать «Разрешить».
6. Дождаться установки профиля и запуска трея на client4.
7. Проверить: ChatGPT/Gemini/YouTube, Avito, AliExpress, Telegram,
   системный прокси `1 / 127.0.0.1:7890`, перезагрузку/автозапуск.

## Откат

Старый профиль `configs\client4` не удаляется. При ошибке:

```powershell
powershell -File C:\KiberkitMini\KiberkitMini.ps1 -Stop
# вернуть settings.json: profile=client4
powershell -File C:\KiberkitMini\KiberkitMini.ps1 -Start
```

На сервере старый peer client4 `10.8.2.4` не трогается до PASS; новый
пилотный peer получает отдельный слот (98).
