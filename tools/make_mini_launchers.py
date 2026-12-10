# Generate Kiberkit Mini launchers and merge Russian UI strings.
# ASCII control files, CRLF for .cmd/.vbs.

import io
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MINI = os.path.join(ROOT, 'mini')


def write(path, text, crlf=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    newline = '\r\n' if crlf else '\n'
    with io.open(path, 'w', encoding='utf-8', newline=newline) as f:
        f.write(text)


start_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
if exist "%~dp0bin\LaunchMini.vbs" (
    start "" wscript.exe //B "%~dp0bin\LaunchMini.vbs"
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0KiberkitMini.ps1"
)
endlocal
'''

stop_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0KiberkitMini.ps1" -Stop
if errorlevel 1 pause
endlocal
'''

install_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0KiberkitMini.ps1" -SetAutostart
pause
endlocal
'''

remove_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0KiberkitMini.ps1" -RemoveAutostart
pause
endlocal
'''

check_cmd = r'''@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key site_intro
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\analyzer.ps1" -FromClipboard -Prompt -Related -NoDefault -Send
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key site_done
pause
'''

mini_window_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0bin\mini-window.ps1"
endlocal
'''

enroll_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0bin\enroll-window.ps1"
endlocal
'''

diagnose_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0bin\diagnose.ps1" (
    echo diagnose.ps1 not found
    pause
    exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\diagnose.ps1" %*
echo.
pause
endlocal
'''

uninstall_cmd = r'''@echo off
setlocal
cd /d "%TEMP%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\uninstall.ps1" %*
echo.
pause
endlocal
'''

update_kit_cmd = r'''@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\update-kit.ps1" %*
echo.
pause
endlocal
'''

launch_vbs = r'''Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
root = fso.GetParentFolderName(fso.GetParentFolderName(WScript.ScriptFullName))
ps = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & root & "\KiberkitMini.ps1"""
sh.Run ps, 0, False
'''

source_offer = '''Kiberkit Mini core: mihomo (Clash.Meta)
Version: v1.19.34
Project: https://github.com/MetaCubeX/mihomo
Source:  https://github.com/MetaCubeX/mihomo/tree/v1.19.34
License: GNU General Public License v3.0
License text: https://github.com/MetaCubeX/mihomo/blob/v1.19.34/LICENSE
Binary: mihomo-windows-amd64-compatible-v1.19.34.zip
SHA256: CD6738D4648CC1A5F48049A1343B697AB510889D648F045C5C780FC1AB443A79

The core is distributed unmodified under GPL-3.0. Source code for this
exact version is available at the URL above. A written offer to provide
the corresponding source is included with the distribution.
'''

ru_extra = {
    'mini_tip': 'Киберкит Мини',
    'mini_tip_running': 'Киберкит Мини: работает',
    'mini_status_stopped': 'Остановлен',
    'mini_status_running': 'Работает: {0}',
    'mini_start': 'Запустить',
    'mini_stop': 'Остановить',
    'mini_profiles': 'Профиль',
    'mini_sysproxy': 'Системный прокси',
    'mini_autostart': 'Автозапуск',
    'mini_logs': 'Логи',
    'mini_diag': 'Диагностика',
    'mini_checksite': 'Check-Site',
    'mini_update': 'Обновить профиль',
    'mini_update_kit': 'Обновить кит',
    'mini_exit': 'Выход',
    'mini_no_profile': 'Не найден профиль в configs',
    'mini_crash': 'Ядро неожиданно остановилось',
    'mini_lease_inuse': 'Профиль уже используется: {0}',
    'mini_lease_revoked': 'Профиль отозван или неизвестен',
    'mini_update_ok': 'Профиль обновлён',
    'mini_update_failed': 'Обновление не удалось: {0}',
    'win_title': 'Киберкит Мини',
    'win_working': 'Работает',
    'win_stopped': 'Остановлен',
    'win_control': 'Управление',
    'win_control_on': 'Подключение активно',
    'win_control_off': 'Подключение выключено',
    'win_disconnect': 'Отключить',
    'win_connect': 'Подключить',
    'win_proxy': 'Системный прокси',
    'win_ports': 'Порты',
    'win_connection': 'Подключение',
    'win_channel': 'Канал',
    'win_exit': 'Выход',
    'win_vps': 'VPS',
    'win_uptime': 'Время',
    'win_traffic': 'Трафик',
    'win_speed': 'Сейчас',
    'win_in': 'Вход',
    'win_out': 'Исход',
    'win_conns': 'Соединений',
    'win_diag': 'Проверка сайта',
    'win_check': 'Проверить',
    'win_via_proxy': 'Через прокси',
    'win_direct': 'Напрямую',
    'win_dns': 'DNS',
    'win_full_diag': 'Полная диагностика',
    'win_logs': 'Логи',
    'win_hide': 'Скрыть',
    'win_profile': 'Профиль',
    'win_server_future': 'Смена сервера — следующий этап',
    'nav_overview': 'Обзор',
    'nav_config': 'Конфиг',
    'nav_diag': 'Диагностика',
    'nav_more': 'Еще',
    'nav_settings': 'Настройки',
    'win_add_widget': 'Добавить виджет',
    'win_open_window': 'Открыть окно',
    'win_tg_connect': 'Подключить ТГ',
    'win_tg_confirm': 'Подтвердите в Telegram',
    'win_tg_missing': 'Telegram не найден',
    'enr_title': 'Подключение к Киберкит',
    'enr_intro': 'Введите имя и отправьте заявку. После подтверждения админом профиль установится автоматически.',
    'enr_name': 'Имя компьютера',
    'enr_send': 'Отправить заявку',
    'enr_check': 'Проверить статус',
    'enr_pending': 'Ожидает подтверждения админом',
    'enr_approved': 'Подключено',
    'enr_rejected': 'Заявка отклонена',
    'enr_error': 'Ошибка',
    'enr_direct': 'Пока ожидание: DIRECT + WARP',
    'enr_no_bootstrap': 'Bootstrap-профиль не найден',
    'enr_existing': 'Уже настроенный профиль не меняется',
    'enr_wait': 'Ожидание...',
    'enr_sending': 'Отправка...',
    'enr_checking': 'Проверяю...',
    'enr_ready': 'Готово к заявке',
    'enr_profile': 'Профиль',
    'enr_close': 'Закрыть',
    'win_close': 'Закрыть',
    'win_error': 'Ошибка',
    'win_settings_restart': 'Перезапустите Мини для смены профиля',
    'win_settings_saved': 'Настройки сохранены',
    'win_status': 'Статус подключения',
    'win_server': 'Сервер',
    'win_checking': 'Проверяю…',
    'win_channel_warp': 'WARP (MASQUE h2)',
    'win_channel_vps': 'VPS (WireGuard)',
    'win_channel_direct': 'Прямой',
    'win_site_ok': 'Сайт работает через прокси',
    'win_site_direct': 'Только напрямую',
    'win_site_dead': 'Сайт не отвечает',
    'win_sample_url': 'https://ya.ru/',
    'win_sec': 'с',
    'win_ms': 'мс',
    'win_gb': 'ГБ',
    'win_mb': 'МБ',
    'win_mbps': 'МБ/с',
}

write(os.path.join(MINI, 'Start-Mini.cmd'), start_cmd, crlf=True)
write(os.path.join(MINI, 'Stop-Mini.cmd'), stop_cmd, crlf=True)
write(os.path.join(MINI, 'Install-Autostart.cmd'), install_cmd, crlf=True)
write(os.path.join(MINI, 'Remove-Autostart.cmd'), remove_cmd, crlf=True)
write(os.path.join(MINI, 'Check-Site.cmd'), check_cmd, crlf=True)
write(os.path.join(MINI, 'Mini-Window.cmd'), mini_window_cmd, crlf=True)
write(os.path.join(MINI, 'Enroll-Mini.cmd'), enroll_cmd, crlf=True)
write(os.path.join(MINI, 'Diagnose-Mini.cmd'), diagnose_cmd, crlf=True)
write(os.path.join(MINI, 'Uninstall.cmd'), uninstall_cmd, crlf=True)
write(os.path.join(MINI, 'Update-Kit.cmd'), update_kit_cmd, crlf=True)
write(os.path.join(MINI, 'bin', 'LaunchMini.vbs'), launch_vbs, crlf=True)
write(os.path.join(MINI, 'VERSION'), '0.1.0\n')
write(os.path.join(MINI, 'core', 'SOURCE-OFFER.txt'), source_offer)

src_ru = os.path.join(ROOT, 'kiberkit', 'bin', 'ru.txt')
lines = []
have = set()
if os.path.exists(src_ru):
    with io.open(src_ru, 'r', encoding='utf-8-sig') as f:
        for line in f.read().splitlines():
            lines.append(line)
            s = line.strip()
            if s and not s.startswith('#') and '=' in s:
                have.add(s.split('=', 1)[0].strip())

lines.append('')
lines.append('# Kiberkit Mini')
for k, v in ru_extra.items():
    if k not in have:
        lines.append(k + '=' + v)

write(os.path.join(MINI, 'bin', 'ru.txt'), '\n'.join(lines) + '\n')
print('MINI LAUNCHERS OK')
