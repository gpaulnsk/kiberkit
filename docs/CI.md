# CI (GitHub Actions)

Дата: 13.12.2026. Ветка `feat/wpf-maui`.

Подготовлены два workflow. Оба проверены на GitHub: первый прогон —
13.12.2026 (Windows/Android success). Локальные сборки и тесты те же
команды проходят на VM.

## windows.yml

Триггеры: push (`main`, `master`, `feat/**`), pull_request, вручную.
`windows-latest`, .NET 11:

- `dotnet test tests/Kiberkit.Tests/Kiberkit.Tests.csproj -c Release`;
- publish `Kiberkit.Windows.Wpf` (self-contained win-x64) и
  `Kiberkit.Admin.Wpf` (framework-dependent);
- скачивает ядро из Release `mihomo-win-v1` (`mihomo.exe`, `LICENSE`,
  `SOURCE-OFFER.txt`, `mihomo.exe.sha256`), кладёт в `out/Kiberkit/core` и
  сверяет SHA256 — без этого шага пакет не запускается;
- пишет `VERSION` (из `Directory.Build.props`) для апдейтера;
- zip `Kiberkit-win.zip` (с `core\mihomo.exe`), `kiberkit-admin-win.zip`,
  `SHA256SUMS`;
- ставит Inno Setup (`choco`), собирает `Kiberkit-setup.exe`
  (per-user, `{localappdata}\Programs\Kiberkit`, без UAC) и добавляет
  его в `SHA256SUMS`;
- artifact `windows`.

## android.yml

Триггеры: теги `v*`, вручную. `windows-latest`:

1. .NET 11, JDK 21, `dotnet workload install maui-android`.
2. Скачивает ядро из Release `android-core-v2` (`mihomo.aar`,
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
  -AarPath .\mihomo.aar -Tag android-core-v2
```

Скрипт пишет `mihomo.aar.sha256`, создаёт Release при необходимости и
загружает оба ассета (`--clobber`). Имена ассетов должны совпадать:
`mihomo.aar`, `mihomo.aar.sha256`; тег — как в `CORE_RELEASE`
(`android-core-v2`: AAR с keepalive-патчем WireGuard-rebind из 0.7.7).

При смене версии mihomo или патчей обёртки: новый тег (`android-core-v3`)
и правка `CORE_RELEASE` в `android.yml`.

## Публикация ядра Windows (один раз на версию mihomo)

Ядро собирается из официального исходника модуля:
`tools/build-mihomo-win.ps1` (VM 100) или кросс-компиляцией на Linux
(Go 1.27.5, `CGO_ENABLED=0`, `GOOS=windows`, `-tags with_gvisor
-trimpath`). `go install pkg@version` не работает: в go.mod mihomo есть
`replace`, поэтому исходник копируется и собирается как main-модуль.

Release `mihomo-win-v1`: `mihomo.exe` (60 354 560 Б, sha256
`2a24a8cb6da949689cb20112a2f413646f152013d81ad1c3941ffa49eea416f4`),
`mihomo.exe.sha256`, `BUILD.txt` (версия, Go, команда, sha256),
`LICENSE`, `SOURCE-OFFER.txt` (GPL-3.0).

Правило: версия ядра в релизе и в `CORE_WIN_RELEASE` (`windows.yml`)
должны совпадать; при обновлении — новый тег и правка `env`.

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
- `windows.yml`: run `49101615301` — success (3m15s), включая
  `Bundle mihomo core` и `Build installer`; артефакты `windows`:
  Kiberkit zip 104 665 326 Б (self-contained, `core\mihomo.exe`),
  setup 73 259 751 Б, Admin zip 2 811 146 Б, SHA256SUMS (все три
  строки проверены на хосте). Предыдущие run `49101056507`,
  `49100291209`, `49095964954` — success.
- Установщик проверен на VM (сборка `49101056507`, состав тот же):
  тихая установка (`/VERYSILENT`) → 269 файлов, 178 412 705 Б,
  `{localappdata}\Programs\Kiberkit`; self-test из установленного
  каталога → PASS (ядро `...\Kiberkit\core\mihomo.exe`,
  deepl 200, exit IP VPS); `unins000.exe /VERYSILENT` → каталог удалён,
  `%APPDATA%\Kiberkit\Kiberkit` сохранён.
- `android.yml`: run `49095965289` — success, 15m17s, включая шаг
  `Verify APK signature` (apksigner); артефакты `android`
  (APK 124 318 295 Б, AAB 121 411 519 Б, SHA256SUMS).
- Release `v0.1.0` (pre-release):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.1.0` —
  Android APK/AAB, Windows zip (Kiberkit с ядром), SHA256SUMS (обновлены
  последними артефактами CI).
- Release `v0.1.1` (pre-release, 13.12.2026):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.1.1` —
  APK 124 731 991 Б (sha256 `9dea5a32…0ee4de`, versionCode 2),
  AAB 121 829 072 Б (`cf5b43ec…94ac53`), setup 73 248 865 Б
  (`4967fbc6…5cbbfb`), Kiberkit zip 104 665 334 Б (`e2aa9f78…9421c1`),
  Admin zip 70 673 300 Б (`2cd9a114…a05105`, self-contained,
  414 файлов), SHA256SUMS.
  Windows run `49116971549` — success; `VERSION` в zip = 0.1.1.
  Пилот: Redmi Note 8 Pro, always-on после перезагрузки, статус UI —
  PASS (`docs/ANDROID-PILOT.md`).
- Release `v0.1.3` (pre-release, Windows, 13.12.2026):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.1.3` —
  setup 73 311 420 Б (`2a5b51fa…ebf6fa`), Kiberkit zip 104 796 935 Б
  (`89243b64…92598e`), Admin zip 70 804 006 Б (`f1669586…4f51e4`),
  SHA256SUMS. Китовая иконка exe/трея, `--exit` для установки поверх
  работающего клиента. Android остаётся 0.1.1.
  Run `49133488236` — success; установка 0.1.1→0.1.3 на ПК владельца,
  профиль сохранён, VPN 7890, gstatic 204.
- Release `v0.1.7` (pre-release, 14.12.2026):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.1.7` —
  APK 124 744 347 Б (`f8645a4d…cc1029`, versionCode 107),
  AAB 121 841 040 Б (`61e6e733…31d5ae`), setup 73 297 711 Б
  (`6455ba43…4fef21`), Kiberkit zip 104 798 726 Б (`eec627cf…d67280`),
  Admin zip 70 804 036 Б (`8e62d522…1b116`), SHA256SUMS.
  Версии Windows/Android синхронизированы; апдейтеры обеих платформ;
  компактное окно 440×560; Android IPv6 в туннеле. GitHub-домены
  DIRECT (иначе TLS через WARP рвался). На ПК владельца 0.1.7
  установлен, апдейтер видит манифест («обновлений нет»).
- Release `v0.2.2` (pre-release, 14.12.2026):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.2.2` —
  APK 124 768 923 Б (`7118243e…c17be1`, versionCode 202),
  AAB 121 867 139 Б (`c12955d2…bd3118`), setup 73 313 665 Б,
  Kiberkit zip 104 798 853 Б, Admin zip; SHA256SUMS; манифесты 0.2.2.
  Windows: новый UI (меню Регистрация/Диагностика, сворачиваемые
  блоки, профиль в Регистрации, настройки на главной).
  Android: вкладка «Через VPN» — галочки для приложений, которым
  нужен туннель; остальные напрямую.
- Release `v0.2.5` (pre-release, 14.12.2026):
  `https://github.com/gpaulnsk/kiberkit/releases/tag/v0.2.5` —
  Android 0.2.5/205 (нижние вкладки, «Настройка приложений», фильтр
  системных), Windows 0.2.5 (видимая карточка обновления, сворачиваемые
  блоки, цветной статус, автоподключение, Telegram через VPS).
  APK/AAB, setup, Kiberkit/Admin zip, SHA256SUMS; манифесты 0.2.5.
  Windows установлен принудительно на ПК владельца: YouTube 200,
  api.telegram.org 302, 7890.
- Установщик `v0.1.1` проверен на VM 100: `install_exit=0`,
  `VERSION=0.1.1`, ядро в `core\`, self-test → **PASS**
  (deepl 200 через VPS, exit IP VPS), `uninstall_exit=0`, каталог
  удалён, `%APPDATA%\Kiberkit\Kiberkit` сохранён.
- Windows-пакет проверен как есть: zip распакован на VM 100 в чистый
  каталог, `--selftest` → PASS (ядро
  `C:\Kiberkit\out\reltest\core\mihomo.exe`, deepl 200 через VPS,
  exit IP VPS, прокси set/reset).
- Release `mihomo-win-v1`: исходник v1.19.34, `BUILD.txt`, GPL-файлы;
  `mihomo.exe` sha256
  `2a24a8cb6da949689cb20112a2f413646f152013d81ad1c3941ffa49eea416f4`.

## Ограничения и следующие шаги

- Workflows проверены GitHub-раннером: `windows.yml` и `android.yml`
  проходят, включая проверку sha256 ядра и подписи APK.
- Нет workflow серверной части: `server/` не менялся и живёт отдельно.
- Публикация релизов (Windows zip/APK/AAB) — вручную из artifacts либо
  отдельным шагом `gh release upload` (Фаза 7).
- Kiberkit поставляется self-contained (win-x64): .NET Runtime не нужен;
  установщик per-user, без UAC. Неподписанный setup.exe может вызвать
  SmartScreen — подпись (SignPath) позже.
- Апдейтер обновляет файлы программы, но `core` защищён: ядро обновляется
  переустановкой нового setup.exe.- Подпись Windows (SignPath) и Play App Signing — позже.
