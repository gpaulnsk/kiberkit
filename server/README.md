# Kiberkit control plane v2 (этап 3)

Сервис на Python stdlib, без внешних зависимостей. Слушает только
`127.0.0.1:8098`; публичные клиентские пути проксирует Caddy, админские
доступны только через SSH/loopback.

## Файлы на VPS

```text
/opt/kiberkit-control/kk_control.py
/opt/kiberkit-control/config.json
/opt/kiberkit-control/profile.template.yaml
/opt/kiberkit-control/admin.token   (600, генерируется на VPS)
/opt/kiberkit-control/control.db
/etc/systemd/system/kit-control.service
```

`config.json` заполняется из `config.example.json`; `server_public_key` —
публичный ключ интерфейса wg0 (не приватный).

## Caddy

Публичные пути:

```caddyfile
handle /api/v2/request* { reverse_proxy 127.0.0.1:8098 }
handle /api/v2/state    { reverse_proxy 127.0.0.1:8098 }
handle /api/v2/report   { reverse_proxy 127.0.0.1:8098 }
```

Админские `/api/v2/admin/*` в Caddy не публикуются. Старый
`reverse_proxy /api/* 127.0.0.1:8099` остаётся для старых endpoint'ов.

## Админский CLI

`kkctl.py` работает только на VPS loopback и читает admin-токен из файла:

```bash
python3 /opt/kiberkit-control/kkctl.py requests
python3 /opt/kiberkit-control/kkctl.py clients
python3 /opt/kiberkit-control/kkctl.py reports
python3 /opt/kiberkit-control/kkctl.py approve <request_id> [slot]
python3 /opt/kiberkit-control/kkctl.py reject <request_id>
python3 /opt/kiberkit-control/kkctl.py revoke <client_id>
```

Локальная админка вызывает его по SSH; токен не покидает VPS.

## Тест

```bash
# заявка
curl -sS -X POST https://kiberkit.duckdns.org/api/v2/request \
  -H 'Content-Type: application/json' \
  -d '{"name":"canary","machine_id":"test","public_key":"<base64-32>"}'

# админ (только на VPS loopback)
curl -sS http://127.0.0.1:8098/api/v2/admin/requests \
  -H "X-Admin-Token: $(cat /opt/kiberkit-control/admin.token)"

curl -sS -X POST http://127.0.0.1:8098/api/v2/admin/requests/<id>/approve \
  -H "X-Admin-Token: $(cat /opt/kiberkit-control/admin.token)" \
  -H 'Content-Type: application/json' -d '{"slot":98}'
```

Профиль v2 содержит `__KK_LOCAL_KEY__`, а не приватный ключ. Peer добавляется
только при approve; `wg0.conf` перед изменением копируется в
`wg0.conf.bak-v2-*`.
