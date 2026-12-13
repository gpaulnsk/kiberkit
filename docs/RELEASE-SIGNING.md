# Release-подпись Android

Дата: 13.12.2026.

## Keystore

- VM 100: `C:\Kiberkit\secrets\kiberkit-release.keystore` (alias `kiberkit`),
  пароль в `C:\Kiberkit\secrets\keystore.pass` (48 hex, без перевода строки).
- Копия на хосте: `C:\Users\Paul\.kiberkit\` (ACL только для пользователя).
- **В git не попадает** (`*.keystore` в `.gitignore`).
- Потеря keystore = невозможность обновлять установленное приложение
  (Android не примет APK с другой подписью). Нужен бэкап в надёжном месте.

## Сборка

`tools/vm-publish-release.ps1` собирает:

- `org.kiberkit.client-Signed.aab` — для Play;
- `org.kiberkit.client-Signed.apk` — для прямой раздачи.

Параметры: `org.kiberkit.client`, targetSdk **36**, minSdk 24.

Артефакты (13.12.2026):

- AAB ~121.4 МБ, APK ~124.3 МБ;
- `apksigner verify --print-certs` — сертификат `CN=Kiberkit`;
- `jarsigner -verify` AAB — OK.

## Особенность apksigner

`apksigner` в этом toolchain не раскрывает `file:` в `--ks-pass`.
Поэтому скрипт читает пароль из файла и передаёт его литерально
(`-p:AndroidSigningKeyPass=$pass`). Для AAB `jarsigner` понимает
и `file:`, но скрипт использует тот же литеральный вариант.

## Проверка

- Release APK установлен на `kk-ui` (с переустановкой — подпись
  отличается от debug), mihomo поднял туннель на профиле
  `kk-wpf-test` (10.8.2.22), сервер видит handshake и трафик.

## Play

Перед публикацией решить: Play App Signing (загружать AAB с upload-key)
или самостоятельная подпись. При Play App Signing этот keystore станет
upload-key; смена ключа — только через поддержку Google.
