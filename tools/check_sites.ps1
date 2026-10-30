$proxy = "http://127.0.0.1:7890"
$tests = @(
    # RU resources — must be DIRECT (200/302 without foreign-IP blocks)
    @('RU','https://www.ozon.ru/'),
    @('RU','https://www.wildberries.ru/'),
    @('RU','https://www.avito.ru/'),
    @('RU','https://www.sberbank.ru/'),
    @('RU','https://www.tinkoff.ru/'),
    @('RU','https://gosuslugi.ru/'),
    @('RU','https://www.nalog.gov.ru/'),
    @('RU','https://vk.com/'),
    @('RU','https://mail.yandex.ru/'),
    @('RU','https://www.banki.ru/'),
    @('RU','https://www.hh.ru/'),
    @('RU','https://www.kinopoisk.ru/'),
    @('RU','https://dzen.ru/'),
    @('RU','https://www.rbc.ru/'),
    # Foreign — must go via WARP
    @('WARP','https://www.youtube.com/'),
    @('WARP','https://x.com/'),
    @('WARP','https://www.reddit.com/'),
    @('WARP','https://www.netflix.com/'),
    @('WARP','https://www.twitch.tv/'),
    @('WARP','https://www.instagram.com/'),
    @('WARP','https://www.facebook.com/'),
    @('WARP','https://www.linkedin.com/'),
    @('WARP','https://en.wikipedia.org/'),
    @('WARP','https://www.bbc.com/'),
    # AI — must go via VPS (Sweden)
    @('VPS','https://chatgpt.com/'),
    @('VPS','https://gemini.google.com/'),
    @('VPS','https://claude.ai/'),
    @('VPS','https://openai.com/'),
    @('VPS','https://chat.deepseek.com/'),
    @('VPS','https://grok.com/')
)
foreach ($t in $tests) {
    $cat = $t[0]; $u = $t[1]
    $r = curl.exe -sS -o NUL -w "%{http_code} t=%{time_total}s" -x $proxy -m 25 --max-redirs 5 $u 2>&1
    Write-Output ("[{0,-4}] {1,-45} exit={2} {3}" -f $cat, $u, $LASTEXITCODE, $r)
}
