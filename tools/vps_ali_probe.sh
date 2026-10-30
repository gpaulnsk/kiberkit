#!/bin/sh
# vps_ali_probe.sh — как AliExpress видит IP VPS (16.10)
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36'
echo "egress: $(curl -sS -m 10 https://api.ipify.org)"
for u in 'https://www.aliexpress.com/' 'https://aliexpress.ru/'; do
  echo "== $u"
  curl -sS -L --max-redirs 8 -m 25 -A "$UA" -H 'Accept-Language: ru-RU,ru;q=0.9' \
    -D /tmp/vs_hdr.txt -o /tmp/vs_body.html \
    -w 'code=%{http_code} final=%{url_effective} hops=%{num_redirects} size=%{size_download} time=%{time_total}\n' "$u"
  grep -iE 'x-rule-name|bxpunish|^location' /tmp/vs_hdr.txt | head -5
  grep -o -m1 '<title>[^<]*' /tmp/vs_body.html | head -c 120
  echo
  printf 'punish_body='
  grep -c 'punish' /tmp/vs_body.html
done
