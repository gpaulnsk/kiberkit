# Киберкит Мини — enrollment и pending (этап 4)

## Первый запуск

1. `Enroll-Mini.cmd`.
2. Ввести имя компьютера.
3. «Отправить заявку».
4. Пока админ не подтвердил, клиент запускает bootstrap DIRECT + WARP.
5. После approve профиль v2 устанавливается в `configs\<name>`, ключ остаётся
   в `data\wg-private.key`, device token — в `configs\<name>\device-token.txt`.
6. Приложение поднимает трей с новым профилем.

## Bootstrap

`bootstrap\warp.yaml` содержит WARP-ключи и **не коммитится** (`gitignore`).
Сборка:

```powershell
tools\make_bootstrap_profile.ps1 -SourceProfile <existing-profile.yaml>
```

В шаблоне нет WireGuard-пира VPS; правила: WhatsApp/Telegram/YouTube через
WARP, остальное DIRECT.

## Диагностика v2

```powershell
mini\Diagnose-V2.cmd
```

URL можно передать аргументом. Отчёт уходит на `/api/v2/report` с device
token; для этого должен быть установлен approved-профиль.

## Approve/reject

Заявки видны в админке (`Start-Admin.cmd`), вкладка «Заявки». Approve выдаёт
профиль и peer, reject закрывает заявку. Approve/reject/revoke требуют
включить «Разрешить изменения» и подтвердить действие.
