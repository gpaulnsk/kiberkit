# CI (GitHub Actions)

Дата: 13.12.2026. Ветка `feat/wpf-maui`.

Подготовлены два workflow. Они ещё **не запускались**: в проекте нет
GitHub-remote, только локальный hub. Локальные сборки и тесты те же
команды уже проходят на VM.

## windows.yml

Триггеры: push (`main`, `master`, `feat/**`), pull_request, вручную.
`windows-latest`, .NET 11:

- `dotnet test tests/Kiberkit.Tests/Kiberkit.Tests.csproj -c Release`;
- publish `Kiberkit.Windows.Wpf` и `Kiberkit.Admin.Wpf`;
- zip `kiberkit-mini-win.zip`, `kiberkit-admin-win.zip`, `SHA256SUMS`;
- artifact `windows`.

## android.yml

Триггеры: теги `v*`, вручную. `windows-latest`:

1. .NET 11, JDK 21, `dotnet workload install maui-android`.
2. Скачивает ядро из Release `android-core-v1` (`mihomo.aar`,
   `mihomo.aar.sha256`), проверяет SHA256.
3. Собирает signed APK и AAB. Если секретов подписи нет — Release
   собирается с debug-ключом (для smoke), релизные артефакты требуют
   секретов.
4. Кладёт в artifact `android`: `kiberkit-android.apk`,
   `kiberkit-android.aab`, `SHA256SUMS`.

Почему AAR не в git: 92 МБ, лимит GitHub 100 МБ на файл и раздувание
истории. AAR живёт как release asset.

## Публикация ядра (один раз на версию mihomo)

AAR собирается на VM 100 (`android/mihomo-mobile/build-aar.ps1`) в
`C:\Kiberkit\out\mihomo.aar`. Перенос на машину с `gh`:

- VM100 → VM101: `scp` с VM100 (LAN, ~4 с на 124 МБ);
- VM101 → хост: `scp` (мелкие файлы стабильны; для 92 МБ проверить
  sha256 после копирования).

Публикация:

```powershell
powershell -File tools\publish-core-release.ps1 `
  -AarPath .\mihomo.aar -Tag android-core-v1
```

Скрипт пишет `mihomo.aar.sha256`, создаёт Release при необходимости и
загружает оба ассета (`--clobber`). Имена ассетов должны совпадать:
`mihomo.aar`, `mihomo.aar.sha256`; тег — как в `CORE_RELEASE`
(`android-core-v1`).

При смене версии mihomo: новый тег (`android-core-v2`) и правка
`CORE_RELEASE` в `android.yml`.

## Секреты Android-подписи

В GitHub → Settings → Secrets and variables → Actions:

- `ANDROID_KEYSTORE_BASE64` — keystore в base64:
  ```powershell
  [Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\Users\Paul\.kiberkit\kiberkit-release.keystore"))
  ```
- `ANDROID_KEYSTORE_PASS` — пароль из `C:\Users\Paul\.kiberkit\keystore.pass`;
- `ANDROID_KEY_ALIAS` — `kiberkit` (необязателен, по умолчанию `kiberkit`).

Пароль передаётся в `dotnet` литерально: `apksigner` в этом toolchain
не раскрывает `file:` (см. `docs/RELEASE-SIGNING.md`).

## Фактическое состояние (13.12.2026)

- Репозиторий: `https://github.com/gpaulnsk/kiberkit` (private),
  ветки `main` и `feat/wpf-maui`, remote `github`.
- Core release: `android-core-v1` —
  `mihomo.aar` 92 525 424 Б, sha256
  `a48c1b9fc4ac1ae34ff81b98034df30e506ee9c873f8bd660d5d8a798d21cb85`,
  рядом `mihomo.aar.sha256`.
- Секреты: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASS`,
  `ANDROID_KEY_ALIAS` (значения не выводятся).
- `windows.yml`: run `49093474445` — success; артефакты `windows`
  (Mini/Admin zip, SHA256SUMS).
- `android.yml`: run `49093473940` — success, 15m54s; артефакты
  `android` (APK 124 318 295 Б, AAB 121 411 542 Б, SHA256SUMS).
- Release `v0.1.0` (pre-release):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.1.0` —
  Android APK/AAB, Windows zip, SHA256SUMS.
- После релиза исправлен формат SHA256SUMS (строки склеивались) и
  добавлена проверка подписи APK через `apksigner` в CI.

## Ограничения и следующие шаги

- Workflows не проверены GitHub-раннером. Первый прогон после создания
  репозитория: `windows.yml` — сразу, `android.yml` — после публикации
  `android-core-v1`.
- Нет workflow серверной части: `server/` не менялся и живёт отдельно.
- Публикация релизов (Windows zip/APK/AAB) — вручную из artifacts либо
  отдельным шагом `gh release upload` (Фаза 7).
- Подпись Windows (SignPath) и Play App Signing — позже.
