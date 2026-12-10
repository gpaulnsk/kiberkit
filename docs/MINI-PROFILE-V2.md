# Киберкит Мини — профиль v2 и keygen (этап 1)

Профиль v2 не содержит приватного ключа. В YAML остаётся placeholder:

```yaml
private-key: __KK_LOCAL_KEY__
```

Клиент подставляет ключ из `data\wg-private.key` при сборке `runtime.yaml`.
Legacy-профили с реальным `private-key` работают без изменений.

## Feature flags

По умолчанию всё выключено. Флаги читаются из `data\features.json` или
переменных `KK_FEATURE_*`:

- `profile.v2` — разрешить подстановку локального ключа;
- `enrollment` — заявка/подтверждение (этап 3+);
- `warp.rotation` — ротация WARP endpoint (этап 4+);
- `admin.write` — запись из админки (этап 5+).

Пример: `shared\features.example.json`.

## Keygen

```powershell
tools\build_keygen.ps1
mini\bin\kk-keygen.exe generate --private mini\data\wg-private.key --public mini\data\wg-public.key
mini\bin\kk-keygen.exe check --private mini\data\wg-private.key --public mini\data\wg-public.key
```

`kk-keygen.exe` не коммитится (`*.exe` в gitignore); сборка выполняется
перед упаковкой клиента. Приватный ключ не печатается в stdout.
При первом чтении Mini ограничивает ACL файла ключа текущим пользователем.
