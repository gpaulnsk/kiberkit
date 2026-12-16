# Shared: контракты Киберкит

- `keygen/` — клиентский `kk-keygen` (Go, стандартный `crypto/ecdh`).
- `profile-v2.schema.json` — metadata профиля v2.
- `profile-v2.example.json` — пример metadata.
- `features.example.json` — feature flags по умолчанию (все выключены).
- `fixtures/profile-v2.example.yaml` — тестовый профиль с placeholder
  `__KK_LOCAL_KEY__`, без реальных ключей.

Профиль v2 не содержит приватного ключа. В YAML остаётся placeholder
`__KK_LOCAL_KEY__`, а Kiberkit подставляет локальный ключ из
`data\wg-private.key` при сборке `runtime.yaml`.

Feature flags читаются из `data\features.json` и/или переменных окружения
`KK_FEATURE_<NAME>` (`KK_FEATURE_PROFILE_V2`, `KK_FEATURE_ENROLLMENT`,
`KK_FEATURE_WARP_ROTATION`, `KK_FEATURE_ADMIN_WRITE`). По умолчанию всё
выключено; legacy-профили работают без флагов.
