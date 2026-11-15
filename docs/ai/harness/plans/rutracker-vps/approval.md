# Утверждение двухуровневого плана: rutracker.org via VPS

Утверждается план из 6 шагов. Работа начнётся только после того, как все шаги будут утверждены, а обязательные детализации заполнены.
Старые записи (задачи, не проверявшиеся по новым правилам) не считаются подтверждением соответствия.
Термины: журнал замеров во времени (трассировка) — сохранённая серия замеров; проверка-условие — обязательная проверка, без которой работа не закрывается.

## Шаги

1. **Проверить rutracker.org с VPS.** Измерить, отдаёт ли VPS (Helsinki, FI) HTTP 200 на форум rutracker.org; от этого зависит нанесение правила; проверка: shell ssh -T root@46.226.165.226 "curl -sS -m 20 -o /dev/null -w '%{http_code}' https://rutracker.org/forum/index.php" Статус: утверждён. SHA-256 шага: b246fc88dc418deedf13466185c2af11c9b1a11da2c61776857979bf2ffeff6d.
2. **Патчер add_rutracker.py и нанесение правила.** Правило DOMAIN-SUFFIX,rutracker.org,ChatGPT-Швеция выше HODCA/MATCH в 20 kit-профилях, Kiber-amnezia-06.yaml и установленном профиле, с бэкапом; проверка: shell python tools/add_rutracker.py --dry-run Статус: утверждён. SHA-256 шага: 578ea69a928817a5b925856b1e4acde0a00d15de0ab3fb25aa688489f0c111b3.
3. **Приёмка конфигов.** Проверить комплект и приоритет правила в rules; проверка: shell python tools/verify_kit.py Статус: утверждён. SHA-256 шага: a0920c0f04a4956372e7b97734671f5d15231ff761f643cf6eb88f36dacdf03f.
4. **Пересборка раздачи.** Пересобрать dist/client-updates, dist/zips и контрольные суммы с новым правилом; проверка: shell powershell -NoProfile -ExecutionPolicy Bypass -File tools/package_client_updates.ps1 Статус: утверждён. SHA-256 шага: 3fa10837ac8ea919fd2af8aaa1ab91106f92ac43417e49f85821041cd80eaede.
5. **UAC-рестарт ядра и проверка маршрута.** Применить профиль в живом ядре (UAC подтверждает человек) и проверить rutracker/Dzen/OpenCode через 127.0.0.1:7890; проверка: shell curl.exe -x http://127.0.0.1:7890 -sS -m 20 -o NUL -w '%{http_code}' https://rutracker.org/forum/index.php Статус: утверждён. SHA-256 шага: d91f022e62c0a6d2d752626b2bb527d368636e6ebde795dd6c976e45e23812bc.
6. **Документация и git.** Обновить PROGRESS.md и CLIENT-UPDATE.md, закоммитить и запушить в hub; проверка: shell git log --oneline -1 Статус: утверждён. SHA-256 шага: 359d774eb961f065d53b5f1599ccd8d44359bb93c33391758fb91fdfdb1ec981.

## Хеши

SHA-256 плана: 3a6b21747c1931d86d09aee5b582fff3c4e6f9b286998b149c0c309745166cc8
SHA-256 профиля: 5c6deee2683e8a612d4f4748470a1e72b23b2e85d163a2d9d962339d17e005fc
Профиль: C:/Temp/!OpenCode-Киберпортал/docs/ai/harness/profiles/cli.json

## Внешняя запись

Файл: C:/Users/Paul2/.config/opencode/approvals/opencode-9df1aa1b/rutracker-vps-8226812b.json
HMAC-SHA256: f908b764caa03451
approved_at: 2026-11-15T08:08:16.338Z approved_by: Paul2
