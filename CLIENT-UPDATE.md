# Выдача киберкита клиентам

Обновлено 16.11.2026. Каталог раздачи — **`kiberkit-client-distr\`**:

```
kiberkit-client-distr\
├── README.txt
├── kiberkit-distr\
│   ├── kiberkit-20261116.zip      программа + скрипты + пустой configs\   (67.6 МБ)
│   └── CHECKSUMS.txt              sha256 архива
└── client-profiles\
    ├── client3.zip … client22.zip профиль клиента (внутри папка clientN\)  (по 0.24 МБ)
    └── CHECKSUMS.txt              sha256 каждого профиля и его yaml
```

Полных наборов «кит + профиль» больше нет: базовый архив выдаётся один раз,
профиль — отдельным маленьким архивом. Так нет дублей на 68 МБ и нельзя
случайно отправить клиенту чужой профиль.

## Что отдать клиенту

1. `kiberkit-distr\kiberkit-<дата>.zip` — один раз (программа, скрипты, README,
   пустая папка `configs\`).
2. `client-profiles\clientN.zip` — его собственный профиль.

Клиент:

1. Распаковывает базовый архив (получает папку `kiberkit\`).
2. Кладёт содержимое `clientN.zip` в `kiberkit\configs\` — внутри должна остаться
   **ровно одна** папка `clientN`.
3. Запускает `Start.bat`; туннель поднимается сам.

Проверка на месте (первая команда должна что-то найти, вторая — ничего):

```
findstr /I "dzen.ru,DIRECT" kiberkit\configs\clientN\profiles\*.yaml
findstr /I "preshared-key" kiberkit\configs\clientN\profiles\*.yaml
```

## Слоты и профили

| Слот | IP | Архив |
|------|----|-------|
| 3 | 10.8.2.3 | `client-profiles\client3.zip` |
| 4 | 10.8.2.4 | `client-profiles\client4.zip` |
| 5 | 10.8.2.5 | `client-profiles\client5.zip` |
| 6 | 10.8.2.6 | `client-profiles\client6.zip` |
| 7 | 10.8.2.7 | `client-profiles\client7.zip` |
| 8 | 10.8.2.8 | `client-profiles\client8.zip` |
| 9 | 10.8.2.9 | `client-profiles\client9.zip` |
| 10 | 10.8.2.10 | `client-profiles\client10.zip` |
| 11 | 10.8.2.11 | `client-profiles\client11.zip` |
| 12 | 10.8.2.12 | `client-profiles\client12.zip` |
| 13 | 10.8.2.13 | `client-profiles\client13.zip` |
| 14 | 10.8.2.14 | `client-profiles\client14.zip` |
| 15 | 10.8.2.15 | `client-profiles\client15.zip` |
| 16 | 10.8.2.16 | `client-profiles\client16.zip` |
| 17 | 10.8.2.17 | `client-profiles\client17.zip` |
| 18 | 10.8.2.18 | `client-profiles\client18.zip` |
| 19 | 10.8.2.19 | `client-profiles\client19.zip` |
| 20 | 10.8.2.20 | `client-profiles\client20.zip` |
| 21 | 10.8.2.21 | `client-profiles\client21.zip` |
| 22 | 10.8.2.22 | `client-profiles\client22.zip` |

Один слот = одно устройство. В архивах приватные ключи — каталог раздачи в git
не попадает (`kiberkit-client-distr/` в `.gitignore`).

## Что внутри профиля (актуальный набор, 16.11.2026)

- **372 правила**; первые: `opencode.ai`, `models.dev` → VPS, затем Дзен →
  DIRECT, `rutracker.org` → VPS, 280 доменов → VPS, 32 → DIRECT,
  `egegesh.ru` и `myttk.ru` → DIRECT (веб-камеры Шерегеша).
- WireGuard `clientN` + Xray `Xray_REALITY_(N-2)` в группе `ChatGPT-Швеция`,
  по умолчанию WG; `preshared-key` отсутствует (с 18.10 сервер без PSK).

## Пересобрать раздачу

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\make_kit_zip.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\package_client_profiles.ps1
python tools\verify_kit.py
```

`verify_kit.py` сверяет каждый `client-profiles\clientN.zip` с
`kiberkit\configs\clientN` побайтово (yaml и `shared_preferences.json`) —
ожидается `RESULT: PASS`.

## Проверка целостности у клиента

```powershell
Get-FileHash clientN.zip -Algorithm SHA256
```

Сверить со строкой `clientN.zip` в `client-profiles\CHECKSUMS.txt`.
