# Сборка и проверка бинарников кита

`kiberkit\KiberportalX\` не хранится в git (`.gitignore`, строка 33): это
вендорские бинарники плюс наши патчи. Здесь зафиксировано, как их получить
и как проверить. Код кита (скрипты, правила, README) версионируется тегами
`kiberkit-<версия>`.

## База

- Вендорский KiberportalX 2.0.1 (установщик `KiberportalX-2.0.1-windows-amd64-setup.exe`).
- `KiberportalX.exe` не менялся: `f8ba0a18…2320`.

## Ядро (GOAMD64=v1, без AVX2)

Вендорское ядро собрано с `GOAMD64=v3` и падает на CPU без AVX2
(например, Celeron G540). Пересборка из открытого исходника:

```bash
git clone --depth 1 https://github.com/appshubcc/Bettbox
cd Bettbox
git checkout 714130a3d746d093f6278c0503dac9e2e43fd3e3
cd core
CGO_ENABLED=0 GOOS=windows GOARCH=amd64 GOAMD64=v1 \
  go build -trimpath -o KiberportalXCore.exe .
```

- Go 1.24.6, сборка на Linux (cross-compile).
- Результат: `KiberportalXCore.exe` = `51de0f44…10db`.

## Патч службы

Служба проверяет SHA256 ядра, вшитый при сборке (`env!("TOKEN")`).
В `KiberportalXHelperService.exe` заменяются **оба** вхождения старого
хеша `4cd2f140…ad970` на новый `51de0f44…10db` (та же длина, PE не
затрагивается).

- Результат: `KiberportalXHelperService.exe` = `3ead4793…a241`.

## Патч приложения

`data\app.so` содержит вшитый `CORE_SHA256` (хеш вендорского ядра) и
сравнивает с ним ответ службы. Вхождение `4cd2f140…ad970` заменяется на
`51de0f44…10db`.

- Результат: `data\app.so` = `8adb3d02…f176`.

## Проверка

```powershell
python tools\verify_binaries.py
```

Ожидается: токен в helper — 2 вхождения, в `app.so` — 1 вхождение,
`RESULT: PASS`.

## Архивы по версиям

Сайт хранит `latest/` и 3 предыдущих версии в `archive/`. SHA256 китов:

| Версия | SHA256 кита |
|---|---|
| 3.10.30 | `A0E6E767…0C78` |
| 3.10.34 | `4D3CB653…9A84` |
| 3.10.35 | `8F2BFA35…B9D1` |
| 3.10.36 | `8161C030…39FA` |
| 3.10.37 | `7542D06C…7036` |
| 3.10.38 | `049456EF…65D8` |
| 3.10.39 | `80419FB9…028A` |
| 3.10.40 | `D079F508…2E61` |

## Решение

Ядро **v1** (`GOAMD64=v1`) принято как постоянное: работает на любом
x86-64, включая Celeron G540 без AVX2. Вендорское v3 не используем.

## Windows-клиент и админ на .NET 10 (с 0.7.9)

Начиная с 0.7.9 Windows-приложения (`Kiberkit.Windows.Wpf`,
`Kiberkit.Admin.Wpf`, `Kiberkit.Core.Windows`) собираются под
`net10.0-windows`; `Kiberkit.Core` мультитаргет `net10.0;net11.0`.
Причина: .NET 11 поднял базовую ISA x64 до x86-64-v2 (обязательны
SSE4.1/SSE4.2/POPCNT/CX16), и на AMD Phenom II (K10, без SSE4.2)
клиент 0.7.8 не запускался. .NET 10 LTS остаётся на x86-64-v1 (SSE2).
`windows.yml` ставит SDK 10.0.x и 11.0.x; тесты и Android остаются на net11.

## Ограничения

- Патченные бинарники существуют только в опубликованных архивах; при
  потере сайта их можно восстановить по этому рецепту из вендорской базы.
- `kiberkit\configs` (профили с ключами) в git не попадает по безопасности.
