# Telegram: собственный MTProto-прокси на VPS

Статус: **работает с 16.11.2026**, зафиксирована конфигурация.
Сервер: `46.226.165.226` (Helsinki, FI), служба `mtprotoproxy` (systemd).

## Зачем

- Хосты пула `tg-ws-proxy` (`kws*.co.uk`) за Cloudflare: с домашнего ISP
  TLS-рукопожатие к ним рвётся → пул `unavailable` → медиа не грузится.
- Классический MTProto-прокси на иностранном VPS ТСПУ режет по сигнатуре
  (на прокси было 46 живых соединений и **1041 в `FIN_WAIT1`** — обрыв на лету).
  Поэтому включён **fake-TLS**: поток выглядит как HTTPS к `www.microsoft.com`.
- Скорость: без middle-proxy медиа шло тяжело; с `USE_MIDDLE_PROXY = True`
  стало «в разы лучше» (подтверждено пользователем 16.11).

## Рабочая конфигурация `/opt/mtproto/config.py`

```python
PORT = 2443
USERS = {"paul": "48f0abae439b0015c2ac1ba1abdf1fc2"}
PREFER_IPV6 = False
USE_MIDDLE_PROXY = True
VERBOSE = True
TLS_DOMAIN = "www.microsoft.com"
```

Ключевые решения и почему:

| Параметр | Значение | Причина |
|---|---|---|
| `PREFER_IPV6` | `False` | IPv6 с VPS до дата-центров Telegram не работает: `Unable to connect to 2001:67c:…:443`; сообщения шли, медиа — нет |
| `USE_MIDDLE_PROXY` | `True` | middle-proxy Telegram = мультиплексирование и нормальная скорость медиа |
| `TLS_DOMAIN` | `www.microsoft.com` | fake-TLS: маскирует MTProto под HTTPS, обходит DPI |
| порт | 2443 | 443 занят контейнером `amnezia-xray`, 8443 — Xray REALITY |

## Несколько портов и автопереключение (17.11)

Провайдер периодически «душит» поток: медиа то идёт, то нет. Поэтому прокси
поднят на **трёх портах** с одним секретом:

| Порт | Служба | Каталог |
|---|---|---|
| 2443 | `mtprotoproxy` | `/opt/mtproto` |
| 2053 | `mtprotoproxy-2053` | `/opt/mtproto-2053` |
| 10443 | `mtprotoproxy-10443` | `/opt/mtproto-10443` |

Установка дополнительных портов: `tools\vps\setup_mtproto_multi.sh`
(идемпотентно: копирует код, пишет `config.py` и unit, включает автозапуск).

В Telegram: добавить все три записи и включить **«Автопереключение прокси»** —
клиент сам уходит на следующий порт, когда текущий деградирует. Секрет один и
тот же (`ee48f0…`), меняется только порт.

Проверка портов с клиента:

```powershell
foreach ($p in 2443,2053,10443) { Test-NetConnection 46.226.165.226 -Port $p -InformationLevel Quiet }
```

## Подключение в Telegram

Ссылка (fake-TLS, секрет `ee…`):

```
tg://proxy?server=46.226.165.226&port=2443&secret=ee48f0abae439b0015c2ac1ba1abdf1fc27777772e6d6963726f736f66742e636f6d
```

Telegram → Настройки → Продвинутые → Тип подключения → Добавить прокси → MTProto
(сервер `46.226.165.226`, порт `2443`, секрет из ссылки). Записей может быть
несколько — Telegram хранит их списком и переключает в два клика.

## Установка с нуля

```powershell
scp tools\setup_mtproto_proxy.sh root@46.226.165.226:/tmp/
ssh root@46.226.165.226 "sh /tmp/setup_mtproto_proxy.sh"
```

Скрипт генерирует **новый** секрет и печатает готовые `tg://`-ссылки (обычную,
`dd…` и `ee…`). После установки проверить конфиг: `PREFER_IPV6 = False`,
`USE_MIDDLE_PROXY = True`, `TLS_DOMAIN` задан (см. выше).

## Проверка

```powershell
ssh root@46.226.165.226 "sh /tmp/mtproto_check.sh"
```

Ожидается: `active`, ненулевые `estab`, в логе `Stats … paul: N connects (M current), X MB, Y msgs`.
На клиенте: `Get-NetTCPConnection -OwningProcess (Get-Process Telegram).Id` —
соединения на `46.226.165.226:2443`.

## Известные грабли

- **IPv6**: при `PREFER_IPV6 = True` медиа не работает, хотя текст идёт.
- **Правка конфига через PowerShell-строку** ломает Python (кавычки):
  конфиг заливать только `scp` файла.
- **Порт 443** сейчас занят `amnezia-xray`; если понадобится 443 с реальным SNI —
  сначала перевесить контейнер, потом менять порт прокси.
- Секрет — это пароль доступа к прокси; в git не писать (этот файл его содержит,
  поэтому обращаться с ним как с локальным).

## TODO для Киберкита (после переносимой платформы)

См. `docs\PORTABLE-FIELD-PLAN.md`, раздел 13. Кратко:

- [ ] `tools\tg-proxy\` — переключатель VPS/tg-ws-proxy + статус по сокетам Telegram;
- [ ] авто-переключение при деградации WS-пула (heartbeat `VPS:2443`);
- [ ] персональные секреты на клиента (`provision_tg_proxy.py`) + учёт трафика;
- [ ] в `clientN.zip` класть две `tg://`-ссылки (VPS и локальный ws) + инструкцию;
- [ ] проверка при сборке раздачи: ссылки валидны, секрет уникален.
