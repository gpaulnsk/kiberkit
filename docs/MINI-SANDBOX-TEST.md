# Приёмка Киберкит Мини в Windows Sandbox

Дата: 06.12.2026. Использован уже существующий стенд из прошлых сессий
(`C:\Temp\!Test opencode\sandbox_test.wsb`), для Мини собран отдельный
`poc\sandbox\mini_test.wsb`:

- шары: `poc\sandbox\share` → `C:\SharedHost`, read-write;
- 6 ГБ, Networking Enable, LogonCommand `run_mini.ps1`;
- в шаре: `kiberkit-mini-0.1.2.zip` (sha `FF88…2311`) и профиль
  `client99` с реальным WG (10.8.2.99) + token;
- результаты: `poc\sandbox\share\results-mini*.txt`.

## Финальный прогон

`31 PASS / 2 FAIL`, функционально прототип работает:

| Проверка | Результат |
|---|---|
| Чистый старт: 7890 свободен, C:\Mini нет | PASS |
| Распаковка zip, core, GPL license | PASS |
| Профиль + token | PASS |
| Start, прокси 7890, API 9090 | PASS (`status=running`) |
| Явный прокси 204, system proxy HTTP 204 | PASS |
| opencode.ai / YouTube / ya.ru | 200 / 200 / 200 |
| Telegram SOCKS5 7890 | 200 |
| Check-Site ya.ru | kit=200 |
| Трей-процесс, автозапуск set/remove | PASS |
| Stop, порты освобождены | PASS |
| Update `-Check` и `-Force` | PASS, конфиг сохранён |
| Uninstall (keep configs) | PASS, configs сохранены |
| Восстановление прокси после uninstall | PASS |

## Два FAIL — среда Sandbox

1. **`system proxy set`**: Sandbox при каждом запуске имеет
   предустановленный прокси `1 / 127.0.0.1:7890` (даже если убрать
   прокси в HKCU хоста). Мини пытается выставить тот же `7890`, и
   Sandbox-интеграция не даёт проверить это значение.
   - Отдельный тест записи в HKCU в Sandbox: `main=1/127.0.0.1:7891`,
     `child=1/127.0.0.1:7891` — запись и чтение из нового процесса
     работают.
   - На хосте ранее проверено: set `7890→7891`, HTTP 204 через
     системный прокси, reset обратно `7890` — PASS.
   - Вывод: механизм Мини работает; для проверки **дефолтного 7890**
     нужна чистая VM/ПК без встроенного прокси Sandbox.
2. **`site health` прямой проверкой `/health.txt`**: в Sandbox curl
   к `/health.txt` нестабилен (таймауты), хотя прямой
   `/mini/latest-mini.json` и update работают, а с хоста `/health.txt`
   = 200. Это сетевой артефакт Sandbox/URL, не блокер продукта.

## Что подтверждено

Киберкит Мини 0.1.2 на чистой Windows Sandbox: устанавливается из zip,
запускается без UAC, работает через системный/явный прокси, держит
WG/MASQUE, трей и автозапуск, обновляется и удаляется с сохранением
configs. Осталось прогнать дефолтный системный прокси `7890` и
перезагрузку/автозапуск на чистой VM или реальном ПК без прокси хоста.
