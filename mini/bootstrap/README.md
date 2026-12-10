# Bootstrap-профиль (DIRECT + WARP)

Шаблон `warp.yaml.template` используется, пока клиент ждёт подтверждения
админом. В нём нет WireGuard-пира VPS и нет device token.

WARP-ключи в шаблон не входят: `__WARP_PRIVATE_KEY__` и
`__WARP_PUBLIC_KEY__` подставляются при сборке/установке из локального
секрета. Не коммитить реальные ключи.

Ротация WARP endpoint (TTL 20 минут) включается отдельным feature flag
`warp.rotation` после этапа 4. До этого используется fallback-группа.
