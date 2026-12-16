# КИБЕРКИТ — DESIGN.md

Адаптация terminal-native системы OpenCode (awesome-design-md) для
in-product оболочек Киберкит: админки и Киберкит. Это не маркетинговый
cream-вариант, а тёмный TUI-слой: инструмент должен выглядеть как
терминал, а не как лендинг.

## Visual theme

- Плоская тёмная поверхность, без градиентов и теней.
- Всё, что можно, набрано моноширинным шрифтом (Consolas).
- Контейнеры — прямоугольники с hairline-рамкой 1 px, без скруглений.
- Интерактивные элементы — 4 px radius.
- ASCII-маркеры `[+]` / `[-]` / `[x]` вместо декоративных иконок.
- Синий акцент только для действий, выбора и фокуса; статусы —
  семантическими цветами.

## Colors

| Token | Hex | Role |
|---|---|---|
| canvas | `#201d1d` | фон приложения |
| rail | `#1a1717` | левая навигация |
| surface | `#262222` | карточки и строки |
| elevated | `#302c2c` | поля ввода, заголовки таблиц |
| hairline | `#3d3838` | рамки и разделители |
| ink | `#fdfcfc` | основной текст |
| mute | `#9a9898` | вторичный текст |
| accent | `#007aff` | действия, выбор, фокус |
| success | `#30d158` | подключено / успех |
| warning | `#ff9f0a` | предупреждение |
| danger | `#ff3b30` | ошибка / отключение |

## Typography

- Family: `Consolas` (fallback: `IBM Plex Mono`, `Courier New`).
- Page title: 18–20 px bold.
- Card title: 11 px bold, префикс `[+]`.
- Body: 9.5–10 px regular.
- Caption/meta: 8.5 px, цвет `mute`.
- Числа и версии — тем же моноширинным шрифтом, без пропорциональных
  вставок.

## Components

- **Button primary**: accent fill, cream text, 4 px radius, height 34–38.
- **Button secondary**: surface fill, hairline border, ink text.
- **Button danger**: danger fill / danger text only for destructive action.
- **Card**: surface fill, 1 px hairline, no shadow, no radius, padding 16.
- **Table**: elevated header, canvas rows, hairline grid, accent selection.
- **Input**: elevated fill, hairline border, ink text, 4 px radius.
- **Nav**: rail background, hairline right border; active item accent fill.
- **Status**: dot/text in success/warning/danger; no pills with gradients.

## Layout

- Base spacing 8 px; inner card padding 16 px; row height 27–30 px.
- Admin width 900 px; content column follows the widest table (Reports).
- Kiberkit width 1000 px; cards align to an 8 px grid.
- Section titles are plain text with `[+]`; separators are 1 px hairlines.
- No decorative imagery, no shadows, no blur, no glow.

## Do / Don't

- Do keep one accent color and semantic status colors.
- Do use `[+]` / `[-]` markers and monospaced labels.
- Don't use purple, gradients, large rounded cards, or Segoe UI.
- Don't add drop shadows or elevation; depth is only hairline + surface.
- Don't mix proportional fonts into the UI.

## Implementation

- Admin: `admin/KiberkitAdmin.ps1` tokens `$bg`, `$rail`, `$card`,
  `$card2`, `$line`, `$textColor`, `$muted`, `$accent`, `$accent2`,
  `$green`, `$red`.
- Kiberkit: `Kiberkit/bin/Kiberkit-window.ps1` uses the same token names.
- Fonts: all `New-Text` / `New-Button` / grid fonts use `$UiFont`.
