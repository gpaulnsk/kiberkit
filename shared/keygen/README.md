# kk-keygen

Клиентский генератор ключей WireGuard/AmneziaWG. Приватный ключ пишется только
в локальный файл и никогда не печатается в stdout.

## Сборка

Нужен Go 1.22+:

```powershell
cd shared\keygen
go test ./...
go build -trimpath -ldflags "-s -w" -o ..\..\mini\bin\kk-keygen.exe .
```

## Использование

```powershell
# Создать пару; приватный ключ в data\wg-private.key, публичный вывести
mini\bin\kk-keygen.exe generate --private mini\data\wg-private.key --public mini\data\wg-public.key

# Проверить соответствие
mini\bin\kk-keygen.exe check --private mini\data\wg-private.key --public mini\data\wg-public.key
```

`kk-keygen` использует стандартный `crypto/ecdh` X25519, без внешних
зависимостей. На Windows права на файл ключа нужно дополнительно ограничить
через ACL/DPAPI на уровне клиента.
