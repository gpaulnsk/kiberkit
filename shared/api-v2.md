# API v2 — контракт для клиента и админки

Публичные клиентские endpoint'ы (HTTPS, Caddy):

## POST /api/v2/request

Заявка на подключение. Приватный ключ не передаётся.

```json
{
  "name": "client4",
  "machine_id": "....",
  "public_key": "base64-32-byte-public-key",
  "os": "Windows 10 22H2",
  "client_version": "0.2.0"
}
```

Ответ `201`:

```json
{
  "request_id": "req_...",
  "pending_token": "one-time-pending-token",
  "status": "pending",
  "expires_at": "2026-12-11T12:00:00Z"
}
```

Сервер не добавляет peer и не выдаёт профиль до approval.

## GET /api/v2/request/{id}

Заголовок: `Authorization: Bearer <pending_token>`.

```json
{ "status": "pending" }
```

После approval:

```json
{
  "status": "approved",
  "profile_id": "profile_...",
  "device_token": "device-token",
  "profile": "base64-or-text-of-profile-v2"
}
```

`profile` не содержит `private-key`; в YAML остаётся `__KK_LOCAL_KEY__`.

## POST /api/v2/state

`Authorization: Bearer <device_token>`

```json
{ "machine_id": "...", "client_version": "0.2.0", "profile_id": "..." }
```

## POST /api/v2/report

`Authorization: Bearer <device_token>` или ограниченный `pending_token`.

```json
{
  "request_id": "req_...",
  "url": "https://example.com/",
  "proxy": { "http": 200, "time": 0.42 },
  "direct": { "http": 200, "time": 0.31 },
  "dns_ms": 120,
  "route": "ChatGPT-Швеция",
  "exit_ip": "46.226.165.226",
  "client_version": "0.2.0"
}
```

Секреты, приватные ключи и токены в отчётах запрещены.

## Admin endpoints

Только loopback/SSH, не публикуются:

- `GET /admin/requests?status=pending`
- `POST /admin/requests/{id}/approve` — `{server_id, profile_id}`
- `POST /admin/requests/{id}/reject`
- `GET /admin/clients`
- `POST /admin/clients/{id}/revoke`
- `GET /admin/reports`

Каждая операция пишет аудит. Старые `/api/profile` и `/api/report` сохраняются.
